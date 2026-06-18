import 'package:flutter_test/flutter_test.dart';
import 'package:unlimit_hub_flutter/ble/parser/standard_hrm_parser.dart';

void main() {
  group('StandardHrmParser', () {
    group('parseBpm', () {
      test('BPM uint8 — flags bit0=0', () {
        // flags=0x00 → uint8, BPM=75
        final bytes = [0x00, 75];
        expect(StandardHrmParser.parseBpm(bytes), equals(75));
      });

      test('BPM uint16 — flags bit0=1, little-endian', () {
        // flags=0x01 → uint16, BPM=180 (0x00B4 LE: 0xB4, 0x00)
        final bytes = [0x01, 0xB4, 0x00];
        expect(StandardHrmParser.parseBpm(bytes), equals(180));
      });

      test('BPM uint16 — valor > 255', () {
        // BPM=300 = 0x012C → LE: 0x2C, 0x01
        final bytes = [0x01, 0x2C, 0x01];
        expect(StandardHrmParser.parseBpm(bytes), equals(300));
      });

      test('payload vazio retorna null', () {
        expect(StandardHrmParser.parseBpm([]), isNull);
      });

      test('payload de 1 byte retorna null', () {
        expect(StandardHrmParser.parseBpm([0x00]), isNull);
      });

      test('uint16 com payload incompleto retorna null', () {
        // flags=0x01 mas só 2 bytes — falta byte de BPM alto
        expect(StandardHrmParser.parseBpm([0x01, 0x50]), isNull);
      });

      test('BPM=60 uint8', () {
        expect(StandardHrmParser.parseBpm([0x00, 60]), equals(60));
      });

      test('BPM=255 uint8 (máximo)', () {
        expect(StandardHrmParser.parseBpm([0x00, 255]), equals(255));
      });
    });

    group('parseRrIntervals', () {
      test('sem flag RR — retorna vazio', () {
        // flags bit4=0 → sem RR
        final bytes = [0x00, 80];
        expect(StandardHrmParser.parseRrIntervals(bytes), isEmpty);
      });

      test('com RR interval — uint8 BPM + 1 RR value', () {
        // flags=0x10 (bit4=1, uint8 BPM), BPM=70, RR=0x0400 (1024 → 1000ms)
        final bytes = [0x10, 70, 0x00, 0x04];
        final rr = StandardHrmParser.parseRrIntervals(bytes);
        expect(rr.length, equals(1));
        expect(rr[0], equals(1000)); // 1024 * 1000/1024 = 1000ms
      });

      test('payload vazio retorna vazio', () {
        expect(StandardHrmParser.parseRrIntervals([]), isEmpty);
      });
    });
  });
}
