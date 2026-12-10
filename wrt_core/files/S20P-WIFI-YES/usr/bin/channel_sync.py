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
import collections
import fcntl
import functools
import ipaddress
import json
import os
import queue
import re
import shutil
import socket
import stat
import subprocess
import tempfile
import threading
import time
from urllib.parse import urlsplit

PLAYLIST = '/opt/share/iptv/iptv.template.m3u' if os.path.exists('/opt/share/iptv/iptv.template.m3u') else '/root/iptv.template.m3u'
POOL_FILE = '/opt/share/iptv/channel_pool.json' if os.path.exists('/opt/share/iptv/channel_pool.json') else '/etc/channel_pool.json'
LOCK_FILE = '/var/run/channel_sync.lock'

# Keep downloads and temporary output bounded on router flash/tmpfs.
MAX_SOURCE_BYTES = 16 * 1024 * 1024
MAX_POOL_BYTES = 32 * 1024 * 1024
MAX_PROBE_BYTES = 32 * 1024 * 1024
FREE_SPACE_MARGIN = 4 * 1024 * 1024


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


def has_free_space(directory, required):
    try:
        return shutil.disk_usage(directory).free >= required + FREE_SPACE_MARGIN
    except OSError:
        return False


def _new_temp(directory, prefix, suffix=''):
    fd, path = tempfile.mkstemp(prefix=prefix, suffix=suffix, dir=directory)
    try:
        os.fchmod(fd, 0o644)
    except OSError:
        pass
    return fd, path


def log(msg):
    ts = time.strftime('%Y-%m-%d %H:%M:%S')
    try:
        with open(LOG, 'a', encoding='utf-8') as f:
            f.write(f'{ts} {msg}\n')
        # 日志限 64KB；只读取尾部，避免把整个日志载入内存。
        if os.path.getsize(LOG) > 65536:
            with open(LOG, 'rb') as f:
                f.seek(-32768, os.SEEK_END)
                data = f.read()
            fd, tmp = _new_temp(_LOG_DIR, '.channel_sync.log.')
            try:
                with os.fdopen(fd, 'wb') as f:
                    f.write(data[data.find(b'\n') + 1:])
                os.replace(tmp, LOG)
            finally:
                if os.path.exists(tmp):
                    os.unlink(tmp)
    except OSError:
        # Logging must not make the synchronization itself fail.
        pass


def _public_ip(value):
    try:
        ip = ipaddress.ip_address(value.split('%', 1)[0])
    except ValueError:
        return False
    return (ip.is_global and not ip.is_loopback and not ip.is_private
            and not ip.is_link_local and not ip.is_multicast
            and not ip.is_reserved and not ip.is_unspecified)


_PUBLIC_DNS = ('223.5.5.5', '119.29.29.29')


def _ips_via_public_dns(host):
    """Resolve via a public resolver, bypassing Clash Fake-IP.

    The system resolver goes through OpenClash fake-ip mode, which
    answers with 198.18.0.0/15 placeholder addresses. Those are not
    routable answers, so the public-address check rejected every
    source. Querying a public resolver directly yields the real
    addresses; curl is then pinned to a validated one with --resolve.
    """
    for server in _PUBLIC_DNS:
        try:
            r = subprocess.run(['nslookup', host, server],
                               capture_output=True, text=True, timeout=10)
        except Exception:
            continue
        ips = []
        for line in (r.stdout or '').splitlines():
            line = line.strip()
            if not line.startswith('Address:'):
                continue
            value = line.split(':', 1)[1].strip().split('#')[0].strip()
            if value == server:
                continue
            try:
                value = str(ipaddress.ip_address(value))
            except ValueError:
                continue
            if value not in ips:
                ips.append(value)
        if ips:
            return ips
    return []


@functools.lru_cache(maxsize=512)
def _validated_ips(host, port):
    host = host.lower().rstrip('.')
    if host == 'localhost' or host.endswith('.localhost'):
        return ()
    try:
        literal = str(ipaddress.ip_address(host.split('%', 1)[0]))
        return (literal,) if _public_ip(literal) else ()
    except ValueError:
        pass
    ips = _ips_via_public_dns(host)
    if ips:
        # Reject mixed public/private answers so a hostname cannot
        # select an internal address on a later resolver query. Do not
        # fall back to another resolver in that case.
        return tuple(ips) if all(_public_ip(ip) for ip in ips) else ()
    # Public DNS unreachable: fall back to the system resolver only if
    # it returns exclusively public addresses (Fake-IP 198.18/15
    # answers fail _public_ip and are rejected here too).
    try:
        answers = socket.getaddrinfo(host, port, type=socket.SOCK_STREAM)
    except OSError:
        return ()
    values = []
    for answer in answers:
        value = answer[4][0].split('%', 1)[0]
        if value not in values:
            values.append(value)
    if values and all(_public_ip(value) for value in values):
        return tuple(values)
    return ()


def _public_host(host, port):
    return bool(_validated_ips(host, port))


def _curl_resolve_args(url):
    """Pin curl to a validated public address (--resolve host:port:ip)."""
    try:
        parts = urlsplit(url)
        host = (parts.hostname or '').lower().rstrip('.')
        port = parts.port or (443 if parts.scheme == 'https' else 80)
    except ValueError:
        return []
    ips = _validated_ips(host, port)
    if not ips:
        return []
    chosen = next((ip for ip in ips if ':' not in ip), ips[0])
    return ['--resolve', f'{host}:{port}:{chosen}']


def public_url(url):
    """Only allow HTTP(S) URLs whose every resolved address is public."""
    if not isinstance(url, str) or not url or any(ord(c) <= 32 for c in url):
        return False
    if '\\' in url:
        return False
    try:
        parts = urlsplit(url)
        if parts.scheme not in ('http', 'https') or not parts.hostname:
            return False
        if parts.username is not None or parts.password is not None:
            return False
        port = parts.port or (443 if parts.scheme == 'https' else 80)
    except ValueError:
        return False
    return _public_host(parts.hostname, port)


def curl_code(url, timeout=5):
    """返回 (http_code, size)；重定向关闭，私网地址直接拒绝。"""
    if not public_url(url):
        return '000', 0
    try:
        r = subprocess.run(
            ['curl', '-q', '-sS', '--fail', '--noproxy', '*', '--proto', '=http,https',
             '--max-filesize', str(MAX_PROBE_BYTES), '-m', str(timeout),
             '-o', '/dev/null', '-w', '%{http_code}/%{size_download}']
            + _curl_resolve_args(url) + [url],
            capture_output=True, timeout=timeout + 3)
        if r.returncode != 0:
            return '000', 0
        s = r.stdout.decode('utf-8', 'replace').strip()
        if '/' in s:
            c, z = s.split('/', 1)
            if c.isdigit() and z.isdigit():
                return c, int(z)
    except Exception:
        pass
    return '000', 0


def ok(url, timeout=5):
    c, z = curl_code(url, timeout)
    return c == '200' and 40 < z <= MAX_PROBE_BYTES


def parse_m3u(path):
    """流式返回 [(name, url, group)]，忽略 EXTINF 之间的标签行。"""
    if not os.path.isfile(path):
        return []
    out = []
    name = None
    group = ''
    with open(path, encoding='utf-8', errors='replace') as f:
        for raw in f:
            line = raw.strip()
            if not line:
                continue
            if line.startswith('#EXTINF'):
                name = line.rsplit(',', 1)[-1].strip()
                match = re.search(r'group-title="([^"]*)"', line)
                group = match.group(1) if match else ''
                continue
            if name is not None and not line.startswith('#'):
                if line.startswith(('http://', 'https://')):
                    out.append((name, line, group))
                name = None
    return out


def load_playlist():
    """流式读取 (header, [(name, url, entry_block)])，保留完整标签块。"""
    header = '#EXTM3U'
    items = []
    block = None
    name = ''
    with open(PLAYLIST, encoding='utf-8', errors='replace') as f:
        first = f.readline()
        if first.startswith('#EXTM3U'):
            header = first.rstrip('\r\n')
        else:
            f.seek(0)
        for raw in f:
            line = raw.rstrip('\r\n')
            if line.startswith('#EXTINF'):
                block = [line]
                name = line.rsplit(',', 1)[-1].strip()
                continue
            if block is None:
                continue
            block.append(line)
            if line.strip() and not line.lstrip().startswith('#'):
                items.append((name, line.strip(), '\n'.join(block)))
                block = None
    return header, items


def save_playlist(header, items):
    directory = os.path.dirname(PLAYLIST) or '.'
    os.makedirs(directory, exist_ok=True)
    required = len(header.encode('utf-8')) + 1
    for _name, url, block in items:
        lines = block.split('\n')
        lines[-1] = url
        required += len(('\n'.join(lines) + '\n').encode('utf-8'))
    try:
        required += os.path.getsize(PLAYLIST)
    except OSError:
        pass
    if not has_free_space(directory, required):
        raise OSError('insufficient free space for playlist')
    try:
        mode = stat.S_IMODE(os.stat(PLAYLIST).st_mode)
    except OSError:
        mode = 0o644
    fd, tmp = _new_temp(directory, '.iptv.template.', '.sync')
    try:
        os.fchmod(fd, mode)
        with os.fdopen(fd, 'w', encoding='utf-8', newline='\n') as f:
            f.write(header + '\n')
            for _name, url, block in items:
                lines = block.split('\n')
                # entry_block 最后一行是 URL；保留 EXTINF、EXTVLCOPT、KODIPROP 等标签。
                lines[-1] = url
                f.write('\n'.join(lines) + '\n')
            f.flush()
            os.fsync(f.fileno())
        os.replace(tmp, PLAYLIST)
    finally:
        if os.path.exists(tmp):
            os.unlink(tmp)


def fetch_source(tag, url):
    """Download one bounded source to a unique file and return parsed entries."""
    if not public_url(url):
        log(f'源 {tag} 被拒绝：非公网地址或重定向策略不允许')
        return None
    directory = tempfile.gettempdir()
    if not has_free_space(directory, MAX_SOURCE_BYTES):
        log(f'源 {tag} 拉取失败: 临时目录空闲空间不足')
        return None
    fd, path = _new_temp(directory, '.channel_sync.', '.m3u')
    os.close(fd)
    try:
        r = subprocess.run(
            ['curl', '-q', '-sS', '--fail', '--noproxy', '*', '--proto', '=http,https',
             '--max-filesize', str(MAX_SOURCE_BYTES), '-m', '60',
             '-o', path, '-w', '%{http_code}']
            + _curl_resolve_args(url) + [url],
            capture_output=True, timeout=70)
        code = r.stdout.decode('utf-8', 'replace').strip()
        size = os.path.getsize(path)
        if r.returncode != 0 or code != '200':
            raise ValueError(f'curl rc={r.returncode} http={code or "000"}')
        if size <= 0 or size > MAX_SOURCE_BYTES:
            raise ValueError(f'invalid size {size}')
        with open(path, 'rb') as f:
            first = f.readline(256).lstrip()
        if first.startswith(b'\xef\xbb\xbf'):
            first = first[3:]
        if not first.startswith(b'#EXTM3U'):
            raise ValueError('missing EXTM3U header')
        entries = parse_m3u(path)
        if not entries:
            raise ValueError('no usable channels')
        log(f'源 {tag}: {len(entries)} 条 ({size}B)')
        return entries
    except Exception as ex:
        log(f'源 {tag} 拉取失败: {ex}')
        return None
    finally:
        try:
            os.unlink(path)
        except OSError:
            pass


def _json_size_estimate(value):
    if isinstance(value, str):
        return len(value.encode('utf-8')) + 2
    if isinstance(value, dict):
        return 2 + sum(_json_size_estimate(k) + 1 + _json_size_estimate(v)
                       for k, v in value.items())
    if isinstance(value, (list, tuple)):
        return 2 + sum(_json_size_estimate(v) + 1 for v in value)
    if value is None:
        return 4
    if isinstance(value, bool):
        return 4 if value else 5
    return len(str(value))


def write_json_atomic(path, data, reserve=0):
    directory = os.path.dirname(path) or '.'
    os.makedirs(directory, exist_ok=True)
    required = max(reserve, _json_size_estimate(data) * 2 + 4096)
    try:
        required += os.path.getsize(path)
    except OSError:
        pass
    if not has_free_space(directory, required):
        raise OSError('insufficient free space for JSON output')
    fd, tmp = _new_temp(directory, '.' + os.path.basename(path) + '.', '.tmp')
    try:
        with os.fdopen(fd, 'w', encoding='utf-8') as f:
            json.dump(data, f, ensure_ascii=False)
            f.flush()
            os.fsync(f.fileno())
        os.replace(tmp, path)
    finally:
        if os.path.exists(tmp):
            os.unlink(tmp)


def write_new_channels(news):
    directory = os.path.dirname(NEW_FILE) or '.'
    os.makedirs(directory, exist_ok=True)
    required = 256 + sum(len(g.encode('utf-8')) + len(n.encode('utf-8'))
                         + len(u.encode('utf-8')) + 4 for g, n, u in news)
    try:
        required += os.path.getsize(NEW_FILE)
    except OSError:
        pass
    if not has_free_space(directory, required):
        raise OSError('insufficient free space for new-channel report')
    fd, tmp = _new_temp(directory, '.new_channels.', '.tmp')
    try:
        with os.fdopen(fd, 'w', encoding='utf-8') as f:
            f.write('# 每日新频道候选（需人工截图验证台名后再加入）\n')
            f.write(f'# 生成时间 {time.strftime("%Y-%m-%d %H:%M")}  共 {len(news)} 个\n')
            for g, n, u in news:
                f.write(f'{g}|{n}|{u}\n')
            f.flush()
            os.fsync(f.fileno())
        os.replace(tmp, NEW_FILE)
    finally:
        if os.path.exists(tmp):
            os.unlink(tmp)


def acquire_lock():
    try:
        fd = os.open(LOCK_FILE, os.O_RDWR | os.O_CREAT, 0o644)
    except OSError as ex:
        log(f'无法打开同步锁: {ex}')
        return None
    try:
        fcntl.flock(fd, fcntl.LOCK_EX | fcntl.LOCK_NB)
        return fd
    except OSError:
        os.close(fd)
        return None


def sync():
    t0 = time.time()
    log('=== 开始每日频道同步 ===')

    # 1. 拉源；任何一个失败/不完整的源都不会进入池子。
    pool = collections.defaultdict(list)
    pool_group = {}
    for tag, url in SRC_URLS:
        entries = fetch_source(tag, url)
        if not entries:
            continue
        for name, u, g in entries:
            if any(b in u for b in BAD):
                continue
            if u not in pool[name]:
                pool[name].append(u)
            pool_group.setdefault(name, g)

    if not pool:
        log('所有源拉取失败，本次不做任何改动')
        return 1

    if os.path.exists(POOL_FILE):
        try:
            if os.path.getsize(POOL_FILE) > MAX_POOL_BYTES:
                raise ValueError('pool file too large')
            with open(POOL_FILE, encoding='utf-8') as f:
                old = json.load(f)
            if not isinstance(old, dict):
                raise ValueError('invalid pool file')
            for n, urls in old.items():
                if not isinstance(n, str) or not isinstance(urls, list):
                    continue
                for u in urls:
                    if isinstance(u, str) and u not in pool[n]:
                        pool[n].append(u)
        except Exception as ex:
            log(f'旧池子忽略: {ex}')

    try:
        write_json_atomic(POOL_FILE, dict(pool))
    except OSError as ex:
        log(f'池子写入失败: {ex}')
        return 1
    log(f'池子: {len(pool)} 频道 / {sum(len(v) for v in pool.values())} 线路')

    # 2. 读播单，找出公网频道
    if not os.path.exists(PLAYLIST):
        log('播单不存在，跳过同步')
        return 1
    try:
        header, items = load_playlist()
    except OSError as ex:
        log(f'播单读取失败: {ex}')
        return 1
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
    try:
        write_new_channels(news)
    except OSError as ex:
        log(f'新频道报告写入失败: {ex}')
        return 1
    log(f'新频道候选 {len(news)} 个 -> {NEW_FILE}')

    # 6. 写回播单
    if fixed:
        try:
            save_playlist(header, items)
        except OSError as ex:
            log(f'播单写入失败: {ex}')
            return 1
        log('播单已更新（只替换失效线路，频道数不变）')
    else:
        log('播单无需改动')

    status = {'total': len(items), 'net': len(net_items),
              'dead': len(dead), 'fixed': len(fixed), 'unfixed': len(unfixed),
              'new': len(news), 'time': time.strftime('%Y-%m-%d %H:%M')}
    try:
        write_json_atomic(STATUS_FILE, status)
    except OSError as ex:
        log(f'状态写入失败: {ex}')
        return 1
    log(f'=== 完成，耗时 {int(time.time() - t0)}s ===')
    return 0


def main():
    lock_fd = acquire_lock()
    if lock_fd is None:
        log('另一个频道同步正在运行，本次退出')
        return 1
    try:
        return sync()
    finally:
        try:
            fcntl.flock(lock_fd, fcntl.LOCK_UN)
        finally:
            os.close(lock_fd)


if __name__ == '__main__':
    raise SystemExit(main())
