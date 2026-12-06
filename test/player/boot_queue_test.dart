import 'package:flutter_test/flutter_test.dart';
import 'package:watchdog/data/models.dart';
import 'package:watchdog/features/player/domain/boot_queue.dart';
import 'package:watchdog/features/series/domain/playlist.dart';

import '../ui/fakes.dart';

MediaFile _f(int id, [int title = 1]) => mkFile(id, title, 'E0$id.mkv');

Playlist _q([int index = 0, int title = 1]) =>
    Playlist([_f(1, title), _f(2, title), _f(3, title)], index: index);

void main() {
  group('BootQueue', () {
    test('starts booting with the playlist the session was made for', () {
      final q = BootQueue(_q(1));
      expect(q.booting, isTrue);
      expect(q.target.index, 1);
    });

    test('before boot a load only replaces the held target', () {
      final q = BootQueue(_q());
      final other = Playlist([_f(9, 2)]);
      expect(q.load(other), isTrue, reason: 'absorbed: nothing is started');
      expect(q.target, same(other));
      expect(q.booting, isTrue);
    });

    test('the latest request wins and boot starts it once', () {
      final q = BootQueue(_q());
      expect(q.playIndex(2), isTrue);
      expect(q.target.index, 2);
      expect(q.prev(), isTrue);
      expect(q.target.index, 1);
      expect(q.next(), isTrue);
      expect(q.next(), isTrue);
      expect(q.target.index, 2, reason: 'next at the end changes nothing');
      final other = Playlist([_f(9, 2), _f(10, 2)], index: 1);
      q.load(other);
      expect(q.complete(), same(other));
    });

    test('out of range and queue ends keep the target but are absorbed', () {
      final q = BootQueue(_q());
      expect(q.playIndex(7), isTrue);
      expect(q.playIndex(-1), isTrue);
      expect(q.prev(), isTrue);
      expect(q.target.index, 0);
    });

    test('previous never means restart the file while booting', () {
      final q = BootQueue(_q(1));
      q.prev();
      expect(q.target.index, 0);
      q.prev();
      expect(q.target.index, 0);
    });

    test('after boot every request acts as usual', () {
      final q = BootQueue(_q());
      final first = q.complete();
      expect(first.index, 0);
      expect(q.booting, isFalse);
      expect(q.load(_q(2)), isFalse);
      expect(q.playIndex(1), isFalse);
      expect(q.next(), isFalse);
      expect(q.prev(), isFalse);
      expect(q.target, same(first), reason: 'nothing was replaced');
      expect(q.complete(), same(first), reason: 'a second complete is calm');
    });
  });

  group('sameQueue', () {
    test('the same files at another index are the same queue', () {
      final a = _q();
      expect(sameQueue(a, a.jumpTo(2)!), isTrue);
      expect(sameQueue(a, _q(1)), isTrue, reason: 'equal files, new objects');
    });

    test('another file, another length or another title is not', () {
      expect(sameQueue(_q(), Playlist([_f(1), _f(2)])), isFalse);
      expect(sameQueue(_q(), Playlist([_f(1), _f(2), _f(4)])), isFalse);
      expect(sameQueue(_q(), _q(0, 2)), isFalse);
    });

    test('local files without an id are told apart by their path', () {
      MediaFile local(String path) => MediaFile(
        id: -1,
        titleId: -1,
        name: path.split('/').last,
        url: path,
        ext: 'mkv',
        playable: true,
      );
      expect(
        sameQueue(Playlist([local('/a/x.mkv')]), Playlist([local('/a/x.mkv')])),
        isTrue,
      );
      expect(
        sameQueue(Playlist([local('/a/x.mkv')]), Playlist([local('/a/y.mkv')])),
        isFalse,
      );
    });
  });
}
