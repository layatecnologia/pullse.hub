import 'package:flutter_test/flutter_test.dart';
import 'package:unlimit_hub_flutter/ble/parser/nus_commands.dart';
import 'package:unlimit_hub_flutter/ble/parser/nus_parser.dart';

void main() {
  // ── Estrutura de frame ────────────────────────────────────────────────────

  group('NusParser.parseHeader', () {
    test('notifyKey=105 sem isError', () {
      final r = NusParser.parseHeader([0x69, 0x06, 0x48, 0x00, 0x00, 0x00, 0x57]);
      expect(r.notifyKey, equals(105));
      expect(r.isError, isFalse);
    });

    test('isError=true quando bit 7 setado', () {
      // 0xE9 = 0x69 | 0x80
      final r = NusParser.parseHeader([0xE9, 0x00]);
      expect(r.notifyKey, equals(105));
      expect(r.isError, isTrue);
    });

    test('notifyKey=3 (bateria)', () {
      final r = NusParser.parseHeader([0x03, 0x50, 0x00, 0x53]);
      expect(r.notifyKey, equals(3));
      expect(r.isError, isFalse);
    });
  });

  group('NusParser.extractPayload', () {
    test('extrai bytes[1..N-2]', () {
      // [header, p0, p1, CRC]
      final payload = NusParser.extractPayload([0x69, 0x06, 0x48, 0x57]);
      expect(payload, equals([0x06, 0x48]));
    });

    test('frame com 2 bytes retorna vazio', () {
      expect(NusParser.extractPayload([0x03, 0x53]), isEmpty);
    });

    test('frame vazio retorna vazio', () {
      expect(NusParser.extractPayload([]), isEmpty);
    });
  });

  // ── BPM ──────────────────────────────────────────────────────────────────

  group('NusParser.parseBpm', () {
    test('type=6 BPM=72', () {
      // payload: [type=6, errCode=0, bpm=72, ...]
      final result = NusParser.parseBpm([6, 0, 72, 0, 0, 0, 0]);
      expect(result?.bpm, equals(72));
    });

    test('type!=6 retorna null', () {
      // type=14 (SpO2) não deve ser interpretado como BPM
      expect(NusParser.parseBpm([14, 0, 98, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 95]), isNull);
    });

    test('BPM=0 retorna null', () {
      expect(NusParser.parseBpm([6, 0, 0]), isNull);
    });

    test('payload curto retorna null', () {
      expect(NusParser.parseBpm([6, 0]), isNull);
    });

    test('BPM=180 (exercício intenso)', () {
      expect(NusParser.parseBpm([6, 0, 180])?.bpm, equals(180));
    });
  });

  // ── SpO2 ─────────────────────────────────────────────────────────────────

  group('NusParser.parseSpo2', () {
    test('type=14 SpO2=97%', () {
      // payload[0]=type=14, payload[12]=SpO2 (StartHeartRateRsp.acceptData)
      // [14, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 97, 0]
      //   0  1  2  3  4  5  6  7  8  9 10 11  12 13
      final payload = [14, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 97, 0];
      final result = NusParser.parseSpo2(payload);
      expect(result?.spo2Percent, equals(97));
    });

    test('type!=14 retorna null', () {
      final payload = List<int>.filled(14, 0);
      payload[0] = 6; // tipo errado
      payload[12] = 97;
      expect(NusParser.parseSpo2(payload), isNull);
    });

    test('SpO2=0 retorna null', () {
      final payload = List<int>.filled(14, 0);
      payload[0] = 14;
      // payload[12] = 0
      expect(NusParser.parseSpo2(payload), isNull);
    });

    test('payload curto retorna null', () {
      expect(NusParser.parseSpo2([14, 0, 0]), isNull);
    });
  });

  // ── Bateria ───────────────────────────────────────────────────────────────

  group('NusParser.parseBattery', () {
    test('81% sem carregamento', () {
      final result = NusParser.parseBattery([81, 0]);
      expect(result?.percent, equals(81));
      expect(result?.charging, isFalse);
    });

    test('45% carregando', () {
      final result = NusParser.parseBattery([45, 1]);
      expect(result?.percent, equals(45));
      expect(result?.charging, isTrue);
    });

    test('valor acima de 100 clampado a 100', () {
      expect(NusParser.parseBattery([255, 0])?.percent, equals(100));
    });

    test('payload vazio retorna null', () {
      expect(NusParser.parseBattery([]), isNull);
    });
  });

  // ── Sport (passos/calorias) ───────────────────────────────────────────────

  group('NusParser.parseSport', () {
    test('5000 passos, 250 kcal', () {
      // totalSteps = 5000 → 0x001388 → [0x00, 0x13, 0x88]
      // calories   = 250  → 0x0000FA → [0x00, 0x00, 0xFA]
      final payload = [
        0x00, 0x13, 0x88, // steps = 5000
        0x00, 0x00, 0x00, // runningSteps (ignorado)
        0x00, 0x00, 0xFA, // calories = 250
        0x00, 0x00, 0x00, // walkDistance (ignorado)
      ];
      final result = NusParser.parseSport(payload);
      expect(result?.totalSteps, equals(5000));
      expect(result?.calories, equals(250));
    });

    test('payload curto retorna null', () {
      expect(NusParser.parseSport([0, 0, 0, 0, 0]), isNull);
    });

    test('zero passos e zero calorias', () {
      final payload = List<int>.filled(12, 0);
      final result = NusParser.parseSport(payload);
      expect(result?.totalSteps, equals(0));
      expect(result?.calories, equals(0));
    });
  });

  // ── NusCommands ────────────────────────────────────────────────────────────

  group('NusCommands', () {
    test('todos os comandos têm 16 bytes', () {
      expect(NusCommands.startRealtimeHr().length, equals(16));
      expect(NusCommands.stopRealtimeHr().length,  equals(16));
      expect(NusCommands.startSpo2().length,        equals(16));
      expect(NusCommands.stopSpo2().length,         equals(16));
    });

    test('startRealtimeHr: key=0x69, type=6, action=1', () {
      final cmd = NusCommands.startRealtimeHr();
      expect(cmd[0], equals(0x69));  // key=105
      expect(cmd[1], equals(6));     // TYPE_REALTIMEHEARTRATE
      expect(cmd[2], equals(1));     // ACTION_START
    });

    test('stopRealtimeHr: key=0x6A, stopType=1', () {
      final cmd = NusCommands.stopRealtimeHr();
      expect(cmd[0], equals(0x6A)); // key=106
      expect(cmd[1], equals(1));    // stopType HR
    });

    test('startSpo2: key=0x69, type=3, sub=BCD(25)=0x25', () {
      final cmd = NusCommands.startSpo2();
      expect(cmd[0], equals(0x69));
      expect(cmd[1], equals(3));    // TYPE_BLOODOXYGEN
      expect(cmd[2], equals(0x25)); // BCD(25)
    });

    test('stopSpo2: key=0x6A, stopType=3', () {
      final cmd = NusCommands.stopSpo2();
      expect(cmd[0], equals(0x6A));
      expect(cmd[1], equals(3)); // stopType SpO2
    });

    test('CRC correto para startRealtimeHr', () {
      final cmd = NusCommands.startRealtimeHr();
      int expected = 0;
      for (var i = 0; i < 15; i++) expected += cmd[i];
      expect(cmd[15], equals(expected & 0xFF));
    });

    test('CRC correto para startSpo2', () {
      final cmd = NusCommands.startSpo2();
      int expected = 0;
      for (var i = 0; i < 15; i++) expected += cmd[i];
      expect(cmd[15], equals(expected & 0xFF));
    });
  });
}
