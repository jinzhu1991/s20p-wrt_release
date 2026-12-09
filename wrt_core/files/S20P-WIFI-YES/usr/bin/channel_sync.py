#!/usr/bin/env python3
"""频道每日同步：只修复和补充，不删除任何频道。

流程：
1. 拉取 zbds4 / guovin 最新播单
2. 构建 频道名 -> [多条线路] 的池子
3. 测当前播单里所有公网频道的可达性
4. 失效的：从池子里找同名频道的新线路，逐个测，找到可用的就替换
5. 全失效的：保留原样（频道数不减少），写日志报告
6. 池子里有但播单没有的：写 new_channels.txt，等人工验证后加入
"""
import json
import os
import re
import subprocess
import time
import collections
import threading
import queue

PLAYLIST = '/opt/share/iptv/iptv.template.m3u' if os.path.exists('/opt/share/iptv/iptv.template.m3u') else '/root/iptv.template.m3u'
POOL_FILE = '/opt/share/iptv/channel_pool.json' if os.path.exists('/opt/share/iptv/channel_pool.json') else '/etc/channel_pool.json'
def _pick_log_dir():
    for _m in ('/mnt/sd', '/mnt/sda1'):
        if os.path.ismount(_m):
            _d = os.path.join(_m, 'logs')
            try:
                os.makedirs(_d, exist_ok=True)
                return _d
            except OSError:
                pass
    return '/tmp/logs'
_LOG_DIR = _pick_log_dir()
try:
    os.makedirs(_LOG_DIR, exist_ok=True)
except Exception:
    _LOG_DIR = '/tmp/logs'
LOG = _LOG_DIR + '/channel_sync.log'
NEW_FILE = _LOG_DIR + '/new_channels.txt'
STATUS_FILE = _LOG_DIR + '/channel_status.json'

SRC_URLS = [
    ('zbds4', 'https://live.zbds.top/tv/iptv4.m3u'),
    ('guovin', 'https://cdn.jsdelivr.net/gh/Guovin/iptv-api@gd/output/result.m3u'),
]
# 已知失效 CDN 前缀，不纳入池子
BAD = ('63.141.230.178', '107.150.60.122', '207.56.13.146', '38.75.136.137',
       '198.204.228.26', '173.208.', '[2409:', 'epg.pw/stream', 'stream1.freetv.fun')
# 本地/内网线路，跳过检测
LOCAL = ('192.168.100.1:4022', 'xatv-yt.xiancity.cn', '112.46.105.20')


def parallel_map(fn, items, workers=8):
    """路由器 Python 裁剪了 logging，ThreadPoolExecutor 用不了，自己实现并发池"""
    q = queue.Queue()
    for i, it in enumerate(items):
        q.put((i, it))
    results = [None] * len(items)

    def worker():
        while True:
            try:
                i, it = q.get_nowait()
            except queue.Empty:
                break
            try:
                results[i] = fn(it)
            except Exception:
                results[i] = None
            q.task_done()

    ts = [threading.Thread(target=worker, daemon=True) for _ in range(min(workers, max(1, len(items))))]
    for t in ts:
        t.start()
    for t in ts:
        t.join()
    return results


def log(msg):
    ts = time.strftime('%Y-%m-%d %H:%M:%S')
    line = f'{ts} {msg}\n'
    with open(LOG, 'a', encoding='utf-8') as f:
        f.write(line)
    # 日志限 64KB
    try:
        if os.path.getsize(LOG) > 65536:
            d = open(LOG, 'rb').read()[-32768:]
            open(LOG, 'wb').write(d[d.find(b'\n') + 1:])
    except Exception:
        pass


def curl_code(url, timeout=5):
    """返回 (http_code, size)"""
    try:
        r = subprocess.run(
            ['curl', '-sL', '--noproxy', '*', '-o', '/dev/null', '-m', str(timeout),
             '-w', '%{http_code}/%{size_download}', url],
            capture_output=True, timeout=timeout + 3)
        s = r.stdout.decode('utf-8', 'replace').strip()
        if '/' in s:
            c, z = s.split('/', 1)
            return c, int(z or 0)
    except Exception:
        pass
    return '000', 0


def ok(url, timeout=5):
    c, z = curl_code(url, timeout)
    return c == '200' and z > 40


def parse_m3u(path):
    """返回 [(name, url, group)]"""
    if not os.path.exists(path):
        return []
    lines = [l.strip() for l in open(path, encoding='utf-8', errors='replace')
             .read().replace('\r', '\n').split('\n') if l.strip()]
    out = []
    for i, l in enumerate(lines):
        if not l.startswith('#EXTINF'):
            continue
        name = l.rsplit(',', 1)[-1].strip()
        g = re.search(r'group-title="([^"]*)"', l)
        url = ''
        j = i + 1
        while j < len(lines):
            candidate = lines[j].strip()
            if candidate.startswith('#EXTINF'):
                break
            if candidate and not candidate.startswith('#'):
                url = candidate
                break
            j += 1
        if name and url.startswith('http'):
            out.append((name, url, g.group(1) if g else ''))
    return out


def load_playlist():
    """返回 (header, [(name, url, entry_block)])，保留每条频道的完整标签块。"""
    lines = open(PLAYLIST, encoding='utf-8').read().split('\n')
    header = lines[0] if lines and lines[0].startswith('#EXTM3U') else '#EXTM3U'
    items = []
    for i, l in enumerate(lines):
        if not l.startswith('#EXTINF'):
            continue
        block = [l]
        url = ''
        j = i + 1
        while j < len(lines):
            line = lines[j]
            if line.startswith('#EXTINF'):
                break
            block.append(line)
            if line.strip() and not line.lstrip().startswith('#'):
                url = line.strip()
                j += 1
                break
            j += 1
        items.append((l.rsplit(',', 1)[-1].strip(), url, '\n'.join(block)))
    return header, items


def save_playlist(header, items):
    out = [header]
    for name, url, block in items:
        lines = block.split('\n')
        # entry_block 最后一行是 URL；保留 EXTINF、EXTVLCOPT、KODIPROP 等标签。
        lines[-1] = url
        out.extend(lines)
    tmp = PLAYLIST + '.sync.new'
    with open(tmp, 'w', encoding='utf-8', newline='\n') as f:
        f.write('\n'.join(out) + '\n')
    os.replace(tmp, PLAYLIST)


def main():
    t0 = time.time()
    log('=== 开始每日频道同步 ===')

    # 1. 拉源
    pool = collections.defaultdict(list)
    pool_group = {}
    for tag, url in SRC_URLS:
        p = f'/tmp/chk_{tag}.m3u'
        try:
            r = subprocess.run(['curl', '-sL', '--noproxy', '*', '-m', '60',
                                '-o', p, url], capture_output=True, timeout=70)
            ch = parse_m3u(p)
            log(f'源 {tag}: {len(ch)} 条')
            for name, u, g in ch:
                if any(b in u for b in BAD):
                    continue
                if u not in pool[name]:
                    pool[name].append(u)
                pool_group.setdefault(name, g)
        except Exception as ex:
            log(f'源 {tag} 拉取失败: {ex}')

    if not pool:
        log('所有源拉取失败，本次不做任何改动')
        return
    if os.path.exists(POOL_FILE):
        try:
            old = json.load(open(POOL_FILE, encoding='utf-8'))
            for n, urls in old.items():
                for u in urls:
                    if u not in pool[n]:
                        pool[n].append(u)
        except Exception:
            pass
    os.makedirs(os.path.dirname(POOL_FILE), exist_ok=True)
    tmp = POOL_FILE + '.new'
    with open(tmp, 'w', encoding='utf-8') as f:
        json.dump(dict(pool), f, ensure_ascii=False)
    os.replace(tmp, POOL_FILE)
    log(f'池子: {len(pool)} 频道 / {sum(len(v) for v in pool.values())} 线路')

    # 2. 读播单，找出公网频道
    if not os.path.exists(PLAYLIST):
        log('播单不存在，跳过同步')
        return
    header, items = load_playlist()
    net_items = [(idx, n, u, l) for idx, (n, u, l) in enumerate(items)
                 if not any(x in u for x in LOCAL)]
    log(f'播单 {len(items)} 频道，其中公网 {len(net_items)}')

    # 3. 并发测可达性
    def probe(it):
        idx, n, u, l = it
        return idx, n, u, l, ok(u)

    results = parallel_map(probe, net_items, 8)
    dead = [r for r in results if not r[4]]
    log(f'可达 {len(net_items) - len(dead)} / {len(net_items)}，失效 {len(dead)}')

    # 4. 失效的找同名新线路替换
    fixed, unfixed = [], []
    for idx, n, u, l, _ in dead:
        cands = [x for x in pool.get(n, []) if x != u]
        found = None
        for c in cands[:8]:
            if ok(c):
                found = c
                break
        if found:
            items[idx] = (n, found, l)
            fixed.append((n, u, found))
        else:
            unfixed.append((n, u, len(cands)))

    log(f'自动修复 {len(fixed)}，无法修复 {len(unfixed)}（保留原样，未删除）')
    for n, old, new in fixed[:30]:
        log(f'  修复 {n}: {old[:55]} -> {new[:55]}')
    for n, u, cnt in unfixed[:30]:
        log(f'  待查 {n}: 候选{cnt}条全失效, 原线路 {u[:55]}')

    # 5. 新频道报告（池子里有、播单没有）
    cur_names = {n for n, u, l in items}
    cand_new = [(n, urls) for n, urls in pool.items()
                if n not in cur_names and n and len(n) >= 2]

    def probe_new(it):
        n, urls = it
        for u in urls[:3]:
            if ok(u, 4):
                return (pool_group.get(n, ''), n, u)
        return None

    news = [x for x in parallel_map(probe_new, cand_new, 8) if x]
    with open(NEW_FILE, 'w', encoding='utf-8') as f:
        f.write('# 每日新频道候选（需人工截图验证台名后再加入）\n')
        f.write(f'# 生成时间 {time.strftime("%Y-%m-%d %H:%M")}  共 {len(news)} 个\n')
        for g, n, u in news:
            f.write(f'{g}|{n}|{u}\n')
    log(f'新频道候选 {len(news)} 个 -> {NEW_FILE}')

    # 6. 写回播单
    if fixed:
        save_playlist(header, items)
        log('播单已更新（只替换失效线路，频道数不变）')
    else:
        log('播单无需改动')

    status = {'total': len(items), 'net': len(net_items),
              'dead': len(dead), 'fixed': len(fixed), 'unfixed': len(unfixed),
              'new': len(news), 'time': time.strftime('%Y-%m-%d %H:%M')}
    tmp = STATUS_FILE + '.new'
    with open(tmp, 'w', encoding='utf-8') as f:
        json.dump(status, f, ensure_ascii=False, indent=1)
    os.replace(tmp, STATUS_FILE)
    log(f'=== 完成，耗时 {int(time.time() - t0)}s ===')


if __name__ == '__main__':
    main()
