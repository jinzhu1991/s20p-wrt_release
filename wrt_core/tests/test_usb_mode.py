#!/usr/bin/env python3
import os
from pathlib import Path
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[2]
USB_MODE = ROOT / 'wrt_core/files/S20P-WIFI-YES/usr/bin/usb-mode'
MAINTENANCE = ROOT / 'wrt_core/files/S20P-WIFI-YES/usr/lib/libmaintenance.sh'


class UsbModeTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory(prefix='usb-mode-test-')
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name)
        self.bin = self.root / 'bin'
        self.state = self.root / 'state'
        self.init = self.root / 'init.d'
        self.run = self.root / 'run'
        self.sys = self.root / 'sys'
        for directory in (self.bin, self.state, self.init, self.run):
            directory.mkdir()
        self.port = self.sys / 'usb2/1-1/usb2-port1/disable'
        self.port.parent.mkdir(parents=True)
        self.port.write_text('0\n')
        speed = self.sys / 'bus/usb/devices/2-1/speed'
        speed.parent.mkdir(parents=True)
        speed.write_text('480\n')
        self.xhci = self.sys / 'drivers/xhci-mtk'
        self.xhci.mkdir(parents=True)
        (self.xhci / 'unbind').write_text('')
        (self.xhci / 'bind').write_text('')
        (self.state / 'mode').write_text('usb3\n')
        (self.state / 'mounted').write_text('')
        (self.state / 'original_mounts').write_text('')
        (self.state / 'busy').write_text('')
        (self.state / 'uci.log').write_text('')
        (self.state / 'actions.log').write_text('')
        (self.state / 'init.log').write_text('')

        self.make_executable('mountpoint', '''#!/bin/sh
[ "$1" = "-q" ] && shift
grep -Fxq "$1" "$TEST_STATE/mounted"
''')
        self.make_executable('umount', '''#!/bin/sh
if grep -Fxq "$1" "$TEST_STATE/busy"; then exit 1; fi
grep -Fxv "$1" "$TEST_STATE/mounted" >"$TEST_STATE/mounted.tmp"
mv "$TEST_STATE/mounted.tmp" "$TEST_STATE/mounted"
echo "umount $1" >>"$TEST_STATE/actions.log"
''')
        self.make_executable(self.root / 'block', '''#!/bin/sh
echo "block $*" >>"$TEST_STATE/actions.log"
[ "${TEST_REMOUNT_FAIL:-0}" = "0" ] || exit 1
cp "$TEST_STATE/original_mounts" "$TEST_STATE/mounted"
''')
        self.make_executable('uci', '''#!/bin/sh
[ "$1" = "-q" ] && shift
case "$1" in
get)
    [ -f "$TEST_STATE/mode" ] || exit 1
    cat "$TEST_STATE/mode"
    ;;
set)
    echo "$*" >>"$TEST_STATE/uci.log"
    case "$2" in usb_mode.main.mode=*) printf '%s\\n' "${2#*=}" >"$TEST_STATE/mode" ;; esac
    ;;
delete)
    echo "$*" >>"$TEST_STATE/uci.log"
    rm -f "$TEST_STATE/mode"
    ;;
commit)
    echo "$*" >>"$TEST_STATE/uci.log"
    [ "${TEST_COMMIT_FAIL:-0}" = "0" ]
    ;;
*) exit 1 ;;
esac
''')
        self.make_executable('logger', '''#!/bin/sh
echo "$*" >>"$TEST_STATE/actions.log"
''')
        self.make_executable('sleep', '#!/bin/sh\nexit 0\n')
        self.make_executable('sync', '#!/bin/sh\nexit 0\n')
        for service in ('aria2', 'samba4'):
            self.make_executable(self.init / service, '''#!/bin/sh
echo "$(basename "$0") $*" >>"$TEST_STATE/init.log"
''')

        maintenance = MAINTENANCE.read_text()
        maintenance = maintenance.replace(
            '/var/run/router-maintenance.lock',
            str(self.run / 'router-maintenance.lock'))
        (self.root / 'libmaintenance.sh').write_text(maintenance)

        script = USB_MODE.read_text()
        script = script.replace(
            'PORT_GLOB="/sys/bus/usb/devices/usb2/*/usb2-port*/disable"',
            f'PORT_GLOB="{self.sys}/usb2/*/usb2-port*/disable"')
        script = script.replace('XHCI_DEV=11200000.usb', 'XHCI_DEV=test.usb')
        script = script.replace(
            'XHCI_DRV=/sys/bus/platform/drivers/xhci-mtk',
            f'XHCI_DRV={self.xhci}')
        script = script.replace('/sys/bus/usb/devices', str(self.sys / 'bus/usb/devices'))
        script = script.replace('/etc/init.d/', str(self.init) + '/')
        script = script.replace('/sbin/block', str(self.root / 'block'))
        script = script.replace('/var/run', str(self.run))
        script = script.replace('/usr/lib/libmaintenance.sh', str(self.root / 'libmaintenance.sh'))
        self.script = self.root / 'usb-mode'
        self.script.write_text(script)
        self.script.chmod(0o755)

        self.env = {
            **os.environ,
            'PATH': f'{self.bin}:/usr/bin:/bin:/sbin',
            'TEST_STATE': str(self.state),
        }

    def make_executable(self, path, content):
        path = Path(path)
        if not path.is_absolute():
            path = self.bin / path
        path.write_text(content)
        path.chmod(0o755)

    def set_mounts(self, *mounts):
        data = ''.join(f'{mount}\n' for mount in mounts)
        (self.state / 'mounted').write_text(data)
        (self.state / 'original_mounts').write_text(data)

    def run_mode(self, *args):
        return subprocess.run(
            [str(self.script), *args], env=self.env, text=True,
            stdout=subprocess.PIPE, stderr=subprocess.PIPE)

    def test_invalid_mode_does_not_touch_uci_or_port(self):
        result = self.run_mode('apply', 'invalid')
        self.assertNotEqual(result.returncode, 0)
        self.assertIn('Invalid mode', result.stderr)
        self.assertEqual(self.port.read_text().strip(), '0')
        self.assertNotIn('set ', (self.state / 'uci.log').read_text())
        self.assertNotIn('commit ', (self.state / 'uci.log').read_text())

    def test_unmounts_all_mnt_partitions_and_commits_after_success(self):
        mounts = [self.root / 'mnt/sd', self.root / 'mnt/sda1', self.root / 'mnt/custom']
        for mount in mounts:
            mount.mkdir(parents=True)
        self.set_mounts(*(str(mount) for mount in mounts))
        # The production glob is transformed to the test /mnt tree as well.
        script = self.script.read_text().replace('/mnt/*', str(self.root / 'mnt/*'))
        script = script.replace('/mnt/sd /mnt/sda1', f'{mounts[0]} {mounts[1]}')
        self.script.write_text(script)

        result = self.run_mode('apply', 'usb2')
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertEqual(self.port.read_text().strip(), '1')
        actions = (self.state / 'actions.log').read_text()
        for mount in mounts:
            self.assertIn(f'umount {mount}', actions)
        self.assertIn('block mount', actions)
        self.assertIn('samba4 start', (self.state / 'init.log').read_text())
        self.assertIn('aria2 start', (self.state / 'init.log').read_text())
        self.assertIn('set usb_mode.main.mode=usb2', (self.state / 'uci.log').read_text())
        self.assertIn('commit usb_mode', (self.state / 'uci.log').read_text())
        self.assertFalse((self.run / 'router-maintenance.lock').exists())

    def test_busy_partition_restores_prior_unmounts_without_port_change(self):
        first = self.root / 'mnt/sd'
        second = self.root / 'mnt/sda1'
        for mount in (first, second):
            mount.mkdir(parents=True)
        self.set_mounts(str(first), str(second))
        (self.state / 'busy').write_text(f'{second}\n')
        script = self.script.read_text().replace('/mnt/sd /mnt/sda1 /mnt/*', f'{first} {second} {self.root}/mnt/*')
        self.script.write_text(script)

        result = self.run_mode('apply', 'usb2')
        self.assertNotEqual(result.returncode, 0)
        self.assertIn('busy', result.stderr)
        self.assertEqual(self.port.read_text().strip(), '0')
        actions = (self.state / 'actions.log').read_text()
        self.assertIn(f'umount {first}', actions)
        self.assertIn('block mount', actions)
        self.assertIn('samba4 start', (self.state / 'init.log').read_text())
        self.assertNotIn('set ', (self.state / 'uci.log').read_text())

    def test_rebind_failure_rolls_back_and_does_not_commit(self):
        # A directory is writable for test -w but cannot receive echo output.
        (self.xhci / 'bind').unlink()
        (self.xhci / 'bind').mkdir()
        mount = self.root / 'mnt/sd'
        mount.mkdir(parents=True)
        self.set_mounts(str(mount))
        script = self.script.read_text().replace('/mnt/sd /mnt/sda1 /mnt/*', f'{mount} {self.root}/mnt/*')
        self.script.write_text(script)

        result = self.run_mode('apply', 'usb3')
        self.assertNotEqual(result.returncode, 0)
        self.assertIn('rebind', result.stderr)
        self.assertEqual(self.port.read_text().strip(), '0')
        self.assertIn('block mount', (self.state / 'actions.log').read_text())
        self.assertNotIn('commit ', (self.state / 'uci.log').read_text())

    def test_remount_failure_is_reported_and_rolled_back(self):
        mount = self.root / 'mnt/sd'
        mount.mkdir(parents=True)
        self.set_mounts(str(mount))
        script = self.script.read_text().replace('/mnt/sd /mnt/sda1 /mnt/*', f'{mount} {self.root}/mnt/*')
        self.script.write_text(script)
        self.env['TEST_REMOUNT_FAIL'] = '1'

        result = self.run_mode('apply', 'usb2')
        self.assertNotEqual(result.returncode, 0)
        self.assertIn('remount failed', result.stderr)
        self.assertEqual(self.port.read_text().strip(), '0')
        self.assertIn('aria2 start', (self.state / 'init.log').read_text())
        self.assertNotIn('commit ', (self.state / 'uci.log').read_text())

    def test_shared_maintenance_lock_blocks_apply(self):
        lock = self.run / 'router-maintenance.lock'
        lock.mkdir()
        (lock / 'pid').write_text(f'{os.getpid()}\n')
        result = self.run_mode('apply', 'usb2')
        self.assertNotEqual(result.returncode, 0)
        self.assertIn('another maintenance job', result.stderr)
        self.assertEqual(self.port.read_text().strip(), '0')
        self.assertNotIn('set ', (self.state / 'uci.log').read_text())

    def test_status_does_not_acquire_maintenance_lock(self):
        lock = self.run / 'router-maintenance.lock'
        lock.mkdir()
        (lock / 'pid').write_text(f'{os.getpid()}\n')
        result = self.run_mode('status')
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertIn('mode=usb3', result.stdout)
        self.assertTrue(lock.exists())
        self.assertEqual(self.port.read_text().strip(), '0')


if __name__ == '__main__':
    unittest.main()
