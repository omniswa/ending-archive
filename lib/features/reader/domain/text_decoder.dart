import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

Future<String> loadTextInBackground(String path) =>
    Isolate.run(() => decodeTextFile(path));

String decodeTextFile(String path) =>
    decodeTextBytes(File(path).readAsBytesSync());

String decodeTextBytes(Uint8List bytes) {
  if (bytes.length >= 3 &&
      bytes[0] == 0xEF &&
      bytes[1] == 0xBB &&
      bytes[2] == 0xBF) {
    return utf8.decode(bytes.sublist(3), allowMalformed: true);
  }
  if (bytes.length >= 2) {
    if (bytes[0] == 0xFF && bytes[1] == 0xFE) {
      return _utf16(bytes, 2, Endian.little);
    }
    if (bytes[0] == 0xFE && bytes[1] == 0xFF) {
      return _utf16(bytes, 2, Endian.big);
    }
  }
  try {
    return utf8.decode(bytes);
  } on FormatException {
    return latin1.decode(bytes);
  }
}

String _utf16(Uint8List bytes, int offset, Endian endian) {
  final data = ByteData.sublistView(bytes);
  final count = (bytes.length - offset) ~/ 2;
  final units = Uint16List(count);
  for (var i = 0; i < count; i++) {
    units[i] = data.getUint16(offset + i * 2, endian);
  }
  return String.fromCharCodes(units);
}
