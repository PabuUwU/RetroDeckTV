import 'package:flutter_test/flutter_test.dart';
import 'package:retrodecktv/updates.dart';

void main() {
  test('Solo ofrece versiones numéricas posteriores', () {
    expect(newerVersion('0.3.0', '0.3.0'), isFalse);
    expect(newerVersion('0.3.0', '0.2.9'), isFalse);
    expect(newerVersion('0.3.0', '0.10.0'), isTrue);
    expect(newerVersion('0.3.0', '0.4.1-beta'), isFalse);
    expect(newerVersion('0.3.0', '1.0.0'), isTrue);
  });
}
