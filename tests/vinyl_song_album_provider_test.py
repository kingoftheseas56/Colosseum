import importlib.util
import pathlib
import unittest
from unittest.mock import Mock

ROOT = pathlib.Path(__file__).resolve().parents[1]
spec = importlib.util.spec_from_file_location('song_album_provider', ROOT / 'scripts/vinyl/provider.py')
provider = importlib.util.module_from_spec(spec)
spec.loader.exec_module(provider)

VIDEO = 'Obim8BYGnOE'
SHOW = {'name': 'The Eminem Show', 'id': 'MPREb_6hyn9PhqicQ'}


def panel(video=VIDEO, album=SHOW, **extra):
    row = dict({'videoId': video, 'title': 'Till I Collapse (feat. Nate Dogg)', 'videoType': 'MUSIC_VIDEO_TYPE_ATV'}, **extra)
    if album is not None:
        row['album'] = album
    return {'tracks': [row]}


def ask(client, value=VIDEO):
    return provider.handle({'operation': 'songAlbum', 'value': value}, client=client)


class SongAlbumTests(unittest.TestCase):
    def test_single_like_album_is_replaced_by_the_watch_rows_full_album(self):
        client = Mock()
        client.get_watch_playlist.return_value = panel()
        answer = ask(client)
        self.assertEqual(answer['album'], {'name': 'The Eminem Show', 'browseId': 'MPREb_6hyn9PhqicQ'})
        self.assertEqual(answer['videoId'], VIDEO)
        client.get_watch_playlist.assert_called_once_with(videoId=VIDEO, limit=1)

    def test_a_real_single_is_reported_as_the_single(self):
        client = Mock()
        client.get_watch_playlist.return_value = panel(
            album={'name': 'Real Single', 'id': 'MPREb_single00001'})
        self.assertEqual(ask(client)['album'], {'name': 'Real Single', 'browseId': 'MPREb_single00001'})

    def test_missing_album_is_reported_as_none(self):
        client = Mock()
        client.get_watch_playlist.return_value = panel(album=None)
        self.assertIsNone(ask(client)['album'])

    def test_counterpart_video_row_is_accepted(self):
        client = Mock()
        other = 'audioTrack1'
        client.get_watch_playlist.return_value = panel(
            video=other, counterpart={'videoId': VIDEO, 'videoType': 'MUSIC_VIDEO_TYPE_OMV'})
        self.assertEqual(ask(client)['album']['browseId'], SHOW['id'])

    def test_unrelated_first_row_gives_no_album(self):
        client = Mock()
        client.get_watch_playlist.return_value = panel(video='zzzzzzzzzzz')
        self.assertIsNone(ask(client)['album'])

    def test_failure_raises_so_the_caller_keeps_the_original(self):
        client = Mock()
        client.get_watch_playlist.side_effect = RuntimeError('boom')
        with self.assertRaises(provider.ProviderError):
            ask(client)

    def test_invalid_video_id_is_rejected_without_a_request(self):
        client = Mock()
        with self.assertRaises(provider.InvalidArgumentError):
            ask(client, 'not an id')
        client.get_watch_playlist.assert_not_called()

    def test_catalogue_tracks_keep_the_album_browse_id(self):
        record = provider.song_record({'videoId': VIDEO, 'title': 'T', 'artists': [{'name': 'A', 'id': 'UCbRSywya_rl8YS15Lo9ttsA'}],
                                       'album': SHOW})
        self.assertEqual(record['tracks'][0]['albumName'], 'The Eminem Show')
        self.assertEqual(record['tracks'][0]['albumBrowseId'], SHOW['id'])
        bare = provider.song_record({'videoId': VIDEO, 'title': 'T', 'artists': []})
        self.assertNotIn('albumBrowseId', bare['tracks'][0])


if __name__ == '__main__':
    unittest.main()
