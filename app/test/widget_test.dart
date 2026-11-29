// app/test/widget_test.dart — Wake word & widget smoke tests
// ============================================================

import 'package:flutter_test/flutter_test.dart';
import 'package:voiceledger/services/wake_word.dart';

void main() {
  group('stripWake Dora tests', () {
    test('strict mode requires filler + dora', () {
      expect(stripWake('Hey Dora, Ramesh ka kitna baaki hai'),
          'ramesh ka kitna baaki hai');
      expect(stripWake('hii doora'), '');
      expect(stripWake('Dora Ramesh ko rice diya'), isNull);
    });

    test('non-strict mode allows dora alone at start', () {
      expect(stripWake('Dora Ramesh ko rice diya', strictMode: false),
          'ramesh ko rice diya');
    });

    test('extra aliases from Voice Match work', () {
      expect(
        stripWake('hey doraa check stock', extraAliases: ['doraa']),
        'check stock',
      );
    });
  });
}
