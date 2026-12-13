#!/usr/bin/env python3
import datetime
import fcntl
import os
from pathlib import Path
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[2]
EPG_UPDATE = ROOT / 'wrt_core/files/S20P-WIFI-YES/usr/bin/epg_update.sh'
BEIJING = datetime.timezone(datetime.timedelta(hours=8))


class EpgUpdateSecurityTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory(prefix='epg-update-test-')
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name)
        self.bin = self.root / 'bin'
        self.logs = self.root / 'logs'
        self.tmp = self.root / 'tmp'
        self.run = self.root / 'run'
        self.outdir = self.root / 'www/iptv'
        self.fixtures = self.root / 'fixtures'
        for directory in (self.bin, self.logs, self.tmp, self.run, self.outdir, self.fixtures):
            directory.mkdir(parents=True)
        self.output = self.outdir / 'epg.xml'
        self.output.write_text('OLD-GOOD-EPG\n')
        self.playlist = self.root / 'playlist.m3u'
        self.playlist.write_text(''.join(
            f'#EXTINF:-1 tvg-id="c{i}",Channel {i}\nhttps://8.8.8.8/{i}\n'
            for i in range(1, 21)
        ))
        self.today = datetime.datetime.now(datetime.timezone.utc).astimezone(BEIJING).date()
        self.write_fixtures(self.today)

        self.make_executable(self.bin / 'logdir', '''#!/bin/sh
echo "$TEST_LOG_DIR"
''')
        self.make_executable(self.bin / 'df', '''#!/bin/sh
if [ "${TEST_LOW_SPACE:-0}" = "1" ]; then
    printf 'Filesystem 1024-blocks Used Available Capacity Mounted on\\n'
    printf 'fake 100 99 1 99%% /\\n'
    exit 0
fi
exec /bin/df "$@"
''')
        self.make_executable(self.bin / 'curl', '''#!/bin/sh
out=
url=
while [ "$#" -gt 0 ]; do
    case "$1" in
        -o) out="$2"; shift 2 ;;
        *) url="$1"; shift ;;
    esac
done
echo "$url" >>"$TEST_CURL_LOG"
case "$url" in
    *epg.pw*) name=epg_pw ;;
    *peterhchina*) name=epg_ph ;;
    *laobaiepg*) name=epg_lb ;;
    *) exit 2 ;;
esac
case "${TEST_CURL_MODE:-success}" in
    redirect) echo 302; exit 0 ;;
    partial)
        if [ "$name" = epg_pw ]; then
            head -c 1500 "$TEST_FIXTURES/$name.xml" >"$out"
            echo 200
            exit 18
        fi
        ;;
    malformed)
        if [ "$name" = epg_pw ]; then
            head -c 1500 "$TEST_FIXTURES/$name.xml" >"$out"
            echo 200
            exit 0
        fi
        ;;
esac
cp "$TEST_FIXTURES/$name.xml" "$out" || exit 1
echo 200
''')
        self.env = {
            **os.environ,
            'PATH': f'{self.bin}:/usr/bin:/bin:/sbin',
            'TEST_LOG_DIR': str(self.logs),
            'TEST_FIXTURES': str(self.fixtures),
            'TEST_CURL_LOG': str(self.root / 'curl.log'),
        }

    def make_executable(self, path, content):
        path.write_text(content)
        path.chmod(0o755)

    def write_fixtures(self, day):
        for name, mode in (('epg_pw', 'relabel'), ('epg_ph', 'keep'), ('epg_lb', 'shift8')):
            if mode == 'shift8':
                start = datetime.datetime.combine(day, datetime.time.min) - datetime.timedelta(hours=8)
                offset = ' +0000'
            else:
                start = datetime.datetime.combine(day, datetime.time.min)
                offset = ' +0000' if mode == 'relabel' else ' +0800'
            lines = ['<?xml version="1.0" encoding="utf-8"?>', '<tv>']
            for i in range(1, 21):
                lines.append(f'<channel id="c{i}"><display-name>Channel {i}</display-name></channel>')
            for i in range(1, 21):
                for n in range(60):
                    begin = start + datetime.timedelta(minutes=30 * n)
                    end = begin + datetime.timedelta(minutes=30)
                    lines.append(
                        f'<programme start="{begin:%Y%m%d%H%M%S}{offset}" '
                        f'stop="{end:%Y%m%d%H%M%S}{offset}" channel="c{i}">'
                        f'<title lang="zh">Programme {n}</title></programme>')
            lines.append('</tv>')
            (self.fixtures / f'{name}.xml').write_text('\n'.join(lines) + '\n')

    def make_script(self, max_bytes=1048576):
        script = EPG_UPDATE.read_text()
        script = script.replace('MAX_BYTES=67108864', f'MAX_BYTES={max_bytes}')
        script = script.replace('/opt/share/iptv/iptv.template.m3u', str(self.playlist))
        script = script.replace('/root/iptv.template.m3u', str(self.playlist))
        script = script.replace('OUT=/www/iptv/epg.xml', f'OUT={self.output}')
        script = script.replace('/usr/bin/logdir', str(self.bin / 'logdir'))
        script = script.replace('/var/run', str(self.run))
        script = script.replace('/tmp/epg_update.', str(self.tmp / 'epg_update.'))
        script = script.replace('"$RAW1" 500000', '"$RAW1" 1000')
        script = script.replace('"$RAW2" 100000', '"$RAW2" 1000')
        script = script.replace('"$RAW3" 100000', '"$RAW3" 1000')
        path = self.root / 'epg_update.sh'
        path.write_text(script)
        path.chmod(0o755)
        return path

    def run_update(self, script, **env):
        return subprocess.run(
            [str(script)], env={**self.env, **env}, text=True,
            stdout=subprocess.PIPE, stderr=subprocess.PIPE)

    def assert_old_output(self):
        self.assertEqual(self.output.read_text(), 'OLD-GOOD-EPG\n')
        self.assertEqual(list(self.tmp.glob('epg_update.*')), [])
        self.assertEqual(list(self.outdir.glob('.epg.xml.*')), [])

    def test_valid_sources_replace_output_and_normalize_timezones(self):
        result = self.run_update(self.make_script())
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        data = self.output.read_text()
        self.assertIn('<tv>', data)
        self.assertGreaterEqual(data.count('<channel '), 20)
        self.assertGreaterEqual(data.count('<programme '), 1000)
        self.assertIn(f'{self.today:%Y%m%d}000000 +0800', data)
        self.assertNotIn('OLD-GOOD-EPG', data)
        self.assertEqual(list(self.tmp.glob('epg_update.*')), [])
        self.assertEqual(list(self.outdir.glob('.epg.xml.*')), [])

    def test_partial_source_is_rejected_but_other_sources_can_succeed(self):
        result = self.run_update(self.make_script(), TEST_CURL_MODE='partial')
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertNotIn('OLD-GOOD-EPG', self.output.read_text())
        self.assertIn('valid_source=2', (self.logs / 'epg.log').read_text())

    def test_malformed_source_is_not_partially_merged(self):
        result = self.run_update(self.make_script(), TEST_CURL_MODE='malformed')
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertNotIn('OLD-GOOD-EPG', self.output.read_text())
        self.assertIn('valid_source=2', (self.logs / 'epg.log').read_text())

    def test_stale_coverage_does_not_replace_good_output(self):
        stale = self.today - datetime.timedelta(days=30)
        self.write_fixtures(stale)
        result = self.run_update(self.make_script())
        self.assertNotEqual(result.returncode, 0)
        self.assert_old_output()
        self.assertIn('insufficient coverage', (self.logs / 'epg.log').read_text())

    def test_redirect_responses_are_not_followed(self):
        result = self.run_update(self.make_script(), TEST_CURL_MODE='redirect')
        self.assertNotEqual(result.returncode, 0)
        self.assert_old_output()
        self.assertIn('三源全部失败', (self.logs / 'epg.log').read_text())

    def test_oversize_downloads_are_rejected(self):
        result = self.run_update(self.make_script(max_bytes=1024))
        self.assertNotEqual(result.returncode, 0)
        self.assert_old_output()

    def test_low_free_space_prevents_download(self):
        result = self.run_update(self.make_script(), TEST_LOW_SPACE='1')
        self.assertNotEqual(result.returncode, 0)
        self.assert_old_output()
        self.assertFalse((self.root / 'curl.log').exists())

    def test_existing_update_lock_prevents_download(self):
        script = self.make_script()
        lock_path = self.run / 'epg_update.lock'
        with lock_path.open('w') as lock:
            fcntl.flock(lock.fileno(), fcntl.LOCK_EX | fcntl.LOCK_NB)
            result = self.run_update(script)
        self.assertNotEqual(result.returncode, 0)
        self.assert_old_output()
        self.assertFalse((self.root / 'curl.log').exists())


if __name__ == '__main__':
    unittest.main()
