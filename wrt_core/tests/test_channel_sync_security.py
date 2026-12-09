#!/usr/bin/env python3
import importlib.util
import os
from pathlib import Path
import socket
import sys
import tempfile
from types import SimpleNamespace
import unittest
from unittest import mock

sys.dont_write_bytecode = True
ROOT = Path(__file__).resolve().parents[2]
SPEC = importlib.util.spec_from_file_location(
    'channel_sync_security_test',
    ROOT / 'wrt_core/files/S20P-WIFI-YES/usr/bin/channel_sync.py',
)
channel_sync = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(channel_sync)

VALID_M3U = (
    b'#EXTM3U\n'
    b'#EXTINF:-1 group-title="Test",Remote\n'
    b'#EXTVLCOPT:http-user-agent=TestAgent\n'
    b'https://8.8.8.8/stream\n'
)


class ChannelSyncSecurityTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory(prefix='channel-sync-test-')
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name)
        self.old_log = channel_sync.LOG
        self.old_log_dir = channel_sync._LOG_DIR
        channel_sync.LOG = str(self.root / 'channel_sync.log')
        channel_sync._LOG_DIR = str(self.root)
        channel_sync._public_host.cache_clear()

    def tearDown(self):
        channel_sync.LOG = self.old_log
        channel_sync._LOG_DIR = self.old_log_dir
        channel_sync._public_host.cache_clear()

    def test_public_url_rejects_local_and_private_destinations(self):
        for url in (
            'http://127.0.0.1/stream',
            'http://10.1.2.3/stream',
            'http://192.168.1.1/stream',
            'http://169.254.169.254/latest/meta-data',
            'http://[::1]/stream',
            'http://[fc00::1]/stream',
            'http://localhost/stream',
            'file:///etc/passwd',
        ):
            with self.subTest(url=url):
                self.assertFalse(channel_sync.public_url(url))
        self.assertTrue(channel_sync.public_url('http://8.8.8.8/stream'))
        self.assertTrue(channel_sync.public_url('https://1.1.1.1/stream'))

    def test_mixed_public_private_dns_answer_is_rejected(self):
        answers = [
            (socket.AF_INET, socket.SOCK_STREAM, 6, '', ('8.8.8.8', 80)),
            (socket.AF_INET, socket.SOCK_STREAM, 6, '', ('127.0.0.1', 80)),
        ]
        with mock.patch.object(channel_sync.socket, 'getaddrinfo', return_value=answers):
            self.assertFalse(channel_sync.public_url('https://mixed.example/stream'))

    def test_fetch_source_disables_redirects_and_uses_unique_temp_files(self):
        output_paths = []
        commands = []

        def fake_run(command, **_kwargs):
            output = Path(command[command.index('-o') + 1])
            output.write_bytes(VALID_M3U)
            output_paths.append(output)
            commands.append(command)
            return SimpleNamespace(returncode=0, stdout=b'200')

        with mock.patch.object(channel_sync, 'public_url', return_value=True), \
                mock.patch.object(channel_sync, 'has_free_space', return_value=True), \
                mock.patch.object(channel_sync.subprocess, 'run', side_effect=fake_run):
            first = channel_sync.fetch_source('one', 'https://example.com/one.m3u')
            second = channel_sync.fetch_source('two', 'https://example.com/two.m3u')

        self.assertEqual(first, [('Remote', 'https://8.8.8.8/stream', 'Test')])
        self.assertEqual(second, first)
        self.assertNotEqual(output_paths[0], output_paths[1])
        for path in output_paths:
            self.assertFalse(path.exists())
        for command in commands:
            self.assertNotIn('-L', command)
            self.assertIn('--fail', command)
            self.assertIn('--max-filesize', command)
            self.assertEqual(command[command.index('--max-filesize') + 1],
                             str(channel_sync.MAX_SOURCE_BYTES))

    def test_fetch_source_rejects_failed_redirect_and_partial_downloads(self):
        cases = [
            (18, b'200', VALID_M3U),
            (0, b'302', VALID_M3U),
            (0, b'200', b'#EXTM3U\n'),
        ]
        for returncode, code, payload in cases:
            with self.subTest(returncode=returncode, code=code):
                paths = []

                def fake_run(command, **_kwargs):
                    output = Path(command[command.index('-o') + 1])
                    output.write_bytes(payload)
                    paths.append(output)
                    return SimpleNamespace(returncode=returncode, stdout=code)

                with mock.patch.object(channel_sync, 'public_url', return_value=True), \
                        mock.patch.object(channel_sync, 'has_free_space', return_value=True), \
                        mock.patch.object(channel_sync.subprocess, 'run', side_effect=fake_run):
                    self.assertIsNone(channel_sync.fetch_source('bad', 'https://example.com/bad.m3u'))
                self.assertTrue(paths)
                self.assertFalse(paths[0].exists())

    def test_fetch_source_enforces_size_and_free_space(self):
        with mock.patch.object(channel_sync, 'public_url', return_value=True), \
                mock.patch.object(channel_sync, 'has_free_space', return_value=False), \
                mock.patch.object(channel_sync.subprocess, 'run') as run:
            self.assertIsNone(channel_sync.fetch_source('full', 'https://example.com/full.m3u'))
            run.assert_not_called()

        def fake_run(command, **_kwargs):
            output = Path(command[command.index('-o') + 1])
            output.write_bytes(VALID_M3U)
            return SimpleNamespace(returncode=0, stdout=b'200')

        with mock.patch.object(channel_sync, 'public_url', return_value=True), \
                mock.patch.object(channel_sync, 'has_free_space', return_value=True), \
                mock.patch.object(channel_sync, 'MAX_SOURCE_BYTES', 16), \
                mock.patch.object(channel_sync.subprocess, 'run', side_effect=fake_run):
            self.assertIsNone(channel_sync.fetch_source('large', 'https://example.com/large.m3u'))

    def test_sync_lock_is_exclusive_and_released(self):
        lock_path = self.root / 'channel_sync.lock'
        with mock.patch.object(channel_sync, 'LOCK_FILE', str(lock_path)):
            first = channel_sync.acquire_lock()
            self.assertIsNotNone(first)
            try:
                self.assertIsNone(channel_sync.acquire_lock())
            finally:
                os.close(first)
            second = channel_sync.acquire_lock()
            self.assertIsNotNone(second)
            os.close(second)


if __name__ == '__main__':
    unittest.main()
