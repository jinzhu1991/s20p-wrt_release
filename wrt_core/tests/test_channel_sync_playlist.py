#!/usr/bin/env python3
import importlib.util
import pathlib
import tempfile
import sys

sys.dont_write_bytecode = True

root = pathlib.Path(__file__).resolve().parents[2]
spec = importlib.util.spec_from_file_location(
    "channel_sync",
    root / "wrt_core/files/S20P-WIFI-YES/usr/bin/channel_sync.py",
)
module = importlib.util.module_from_spec(spec)
spec.loader.exec_module(module)

with tempfile.TemporaryDirectory() as tmp:
    playlist = pathlib.Path(tmp) / "playlist.m3u"
    playlist.write_text(
        '#EXTM3U\n'
        '#EXTINF:-1 group-title="Test",Channel A\n'
        '#EXTVLCOPT:http-user-agent=TestAgent\n'
        '#KODIPROP:inputstream=inputstream.adaptive\n'
        'http://old.example/stream\n'
        '#EXTINF:-1 group-title="Test",Channel B\n'
        'http://good.example/stream\n',
        encoding='utf-8',
    )
    module.PLAYLIST = str(playlist)
    header, items = module.load_playlist()
    assert header == '#EXTM3U'
    assert items[0][1] == 'http://old.example/stream'
    items[0] = (items[0][0], 'http://new.example/stream', items[0][2])
    module.save_playlist(header, items)
    saved = playlist.read_text(encoding='utf-8')
    assert '#EXTVLCOPT:http-user-agent=TestAgent' in saved
    assert '#KODIPROP:inputstream=inputstream.adaptive' in saved
    assert 'http://new.example/stream' in saved
    assert 'http://old.example/stream' not in saved

    source = pathlib.Path(tmp) / 'source.m3u'
    source.write_text(
        '#EXTM3U\n'
        '#EXTINF:-1 group-title="Test",Remote\n'
        '#EXTVLCOPT:http-user-agent=TestAgent\n'
        'http://remote.example/stream\n',
        encoding='utf-8',
    )
    parsed = module.parse_m3u(str(source))
    assert parsed == [('Remote', 'http://remote.example/stream', 'Test')]

print('PASS: channel sync preserves per-entry M3U tags')
