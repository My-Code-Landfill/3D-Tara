import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../core/models/geometry_types.dart';
import '../../core/models/grid_cell.dart';
import '../../core/models/live_mesh_3d.dart';
import '../../core/models/scan_record.dart';
import '../../core/models/volume_result.dart';

/// Dünyada en çok kullanılan 5 3B (3D) veri formatı.
enum Export3DFormat {
  obj,
  stl,
  ply,
  glb,
  xyz;

  String get extension => name;

  String get displayName => switch (this) {
        Export3DFormat.obj => 'OBJ (Wavefront Mesh)',
        Export3DFormat.stl => 'STL (CAD / 3D Yazıcı)',
        Export3DFormat.ply => 'PLY (Renkli Mesh / Nokta)',
        Export3DFormat.glb => 'GLB (glTF 2.0 İkili 3D)',
        Export3DFormat.xyz => 'XYZ (3D Nokta Bulutu)',
      };

  String get shortLabel => name.toUpperCase();

  String get descriptionTr => switch (this) {
        Export3DFormat.obj =>
          'Blender, AutoCAD, MeshLab ve Maya ile tam uyumlu üçgen ağ.',
        Export3DFormat.stl =>
          'SolidWorks, Fusion 360 ve 3D yazıcılar için kapalı ikili katı model.',
        Export3DFormat.ply =>
          'CloudCompare ve fotogrametri araçları için RGB renkli yüzey ağı.',
        Export3DFormat.glb =>
          'Web, Unity, Unreal ve mobil 3D görüntüleyiciler için tek dosya glTF 2.0.',
        Export3DFormat.xyz =>
          'Civil 3D, QGIS ve haritacılık yazılımları için ham X Y Z R G B bulutu.',
      };

  String get mimeType => switch (this) {
        Export3DFormat.obj => 'text/plain',
        Export3DFormat.stl => 'application/sla',
        Export3DFormat.ply => 'text/plain',
        Export3DFormat.glb => 'model/gltf-binary',
        Export3DFormat.xyz => 'text/plain',
      };
}

class _TriangleMesh {
  /// Düzleştirilmiş köşe koordinatları: [x0, y0, z0, x1, y1, z1, ...].
  final List<double> positions;

  /// Köşe RGB renkleri (0..255): [r0, g0, b0, ...].
  final List<int> colorsRgb;

  /// Üçgen indeksleri (her 3 eleman bir üçgen): [i0, i1, i2, ...].
  final List<int> indices;

  const _TriangleMesh({
    required this.positions,
    required this.colorsRgb,
    required this.indices,
  });

  int get vertexCount => positions.length ~/ 3;
  int get triangleCount => indices.length ~/ 3;
}

/// 3DTARA %100 Çevrimdışı 5 Formatlı 3D Model ve Nokta Bulutu Dışa Aktarıcısı.
///
/// Desteklenen formatlar: `.obj`, `.stl` (binary), `.ply`, `.glb` (glTF 2.0), `.xyz`.
class Model3DExporter {
  /// Seçilen formatta bayt içeriğini deterministik olarak üretir.
  /// Canlı 3B taramalarda (`record.liveMesh`) doğrudan kapalı tam 3B RGB üçgen ağı kullanılır.
  static Uint8List exportBytes({
    required ScanRecord record,
    required Export3DFormat format,
    List<MeasuredPoint3D>? sourcePoints,
  }) {
    final result = record.result;
    final liveMesh = record.liveMesh;
    if (result == null && (liveMesh == null || liveMesh.isEmpty)) {
      throw StateError('İşlenmemiş tarama 3D formatında dışa aktarılamaz.');
    }

    if (liveMesh != null && !liveMesh.isEmpty) {
      final mesh = _fromLiveMesh(liveMesh);
      return switch (format) {
        Export3DFormat.obj => Uint8List.fromList(
            utf8.encode(_exportObjFromMesh(mesh, title: record.title)),
          ),
        Export3DFormat.stl => _exportBinaryStlFromMesh(
            mesh,
            title: record.title,
          ),
        Export3DFormat.ply => Uint8List.fromList(
            utf8.encode(_exportPlyFromMesh(mesh)),
          ),
        Export3DFormat.glb => _exportGlbFromMesh(mesh),
        Export3DFormat.xyz => Uint8List.fromList(
            utf8.encode(_exportXyzFromMesh(mesh)),
          ),
      };
    }

    return switch (format) {
      Export3DFormat.obj => Uint8List.fromList(utf8.encode(exportObj(result!, title: record.title))),
      Export3DFormat.stl => exportBinaryStl(result!, title: record.title),
      Export3DFormat.ply => Uint8List.fromList(utf8.encode(exportPly(result!))),
      Export3DFormat.glb => exportGlb(result!),
      Export3DFormat.xyz => Uint8List.fromList(
          utf8.encode(exportXyz(result!, sourcePoints: sourcePoints)),
        ),
    };
  }

  /// Dışa aktarılan 3D dosyayı cihazın yerel `exports/` klasörüne yazar.
  static Future<File> exportToFile({
    required ScanRecord record,
    required Export3DFormat format,
    List<MeasuredPoint3D>? sourcePoints,
  }) async {
    final bytes = exportBytes(
      record: record,
      format: format,
      sourcePoints: sourcePoints,
    );
    final docs = await getApplicationDocumentsDirectory();
    final exportDir = Directory(p.join(docs.path, 'exports'));
    if (!await exportDir.exists()) {
      await exportDir.create(recursive: true);
    }
    final safeName = sanitizeFilename(record.title);
    final filePath = p.join(
      exportDir.path,
      '3DTARA_${safeName}_${record.id}.${format.extension}',
    );
    final file = File(filePath);
    await file.writeAsBytes(bytes, flush: true);
    return file;
  }

  /// Taramanın özet + tam JSON paketini paylaşım için dosyaya yazar.
  static Future<File> exportScanSummaryJsonFile({
    required ScanRecord record,
  }) async {
    final docs = await getApplicationDocumentsDirectory();
    final exportDir = Directory(p.join(docs.path, 'exports'));
    if (!await exportDir.exists()) {
      await exportDir.create(recursive: true);
    }
    final safeName = sanitizeFilename(record.title);
    final filePath = p.join(
      exportDir.path,
      '3DTARA_${safeName}_${record.id}.json',
    );
    final file = File(filePath);
    const encoder = JsonEncoder.withIndent('  ');
    await file.writeAsString(encoder.convert(record.toJson()), flush: true);
    return file;
  }

  static String sanitizeFilename(String input) {
    final cleaned = input
        .replaceAll(RegExp(r'[^\w\s-]+', unicode: true), '')
        .trim()
        .replaceAll(RegExp(r'\s+'), '_');
    return cleaned.isEmpty ? 'tarama' : cleaned;
  }

  // ==================== 1. WAVEFRONT OBJ ====================

  static String exportObj(VolumeResult result, {String title = '3DTARA_Scan'}) {
    return _exportObjFromMesh(_buildClosedDsmMesh(result), title: title);
  }

  static String _exportObjFromMesh(
    _TriangleMesh mesh, {
    String title = '3DTARA_Scan',
  }) {
    final sb = StringBuffer()
      ..writeln('# 3DTARA Wavefront OBJ Export (Offline)')
      ..writeln('# Vertices: ${mesh.vertexCount}, Triangles: ${mesh.triangleCount}')
      ..writeln('o ${sanitizeFilename(title)}');

    for (var i = 0; i < mesh.vertexCount; i++) {
      final x = mesh.positions[i * 3];
      final y = mesh.positions[i * 3 + 1];
      final z = mesh.positions[i * 3 + 2];
      final r = (mesh.colorsRgb[i * 3] / 255.0).toStringAsFixed(4);
      final g = (mesh.colorsRgb[i * 3 + 1] / 255.0).toStringAsFixed(4);
      final b = (mesh.colorsRgb[i * 3 + 2] / 255.0).toStringAsFixed(4);
      sb.writeln(
        'v ${x.toStringAsFixed(5)} ${y.toStringAsFixed(5)} ${z.toStringAsFixed(5)} $r $g $b',
      );
    }

    for (var t = 0; t < mesh.triangleCount; t++) {
      final a = mesh.indices[t * 3] + 1;
      final b = mesh.indices[t * 3 + 1] + 1;
      final c = mesh.indices[t * 3 + 2] + 1;
      sb.writeln('f $a $b $c');
    }

    return sb.toString();
  }

  // ==================== 2. BINARY STL ====================

  static Uint8List exportBinaryStl(
    VolumeResult result, {
    String title = '3DTARA',
  }) {
    return _exportBinaryStlFromMesh(_buildClosedDsmMesh(result), title: title);
  }

  static Uint8List _exportBinaryStlFromMesh(
    _TriangleMesh mesh, {
    String title = '3DTARA',
  }) {
    final triCount = mesh.triangleCount;
    final byteLen = 84 + triCount * 50;
    final data = ByteData(byteLen);

    // 80-bayt ASCII başlık
    final headerText = '3DTARA Binary STL - ${sanitizeFilename(title)}';
    final headerBytes = utf8.encode(headerText);
    for (var i = 0; i < math.min(80, headerBytes.length); i++) {
      data.setUint8(i, headerBytes[i]);
    }
    data.setUint32(80, triCount, Endian.little);

    var offset = 84;
    for (var t = 0; t < triCount; t++) {
      final i0 = mesh.indices[t * 3] * 3;
      final i1 = mesh.indices[t * 3 + 1] * 3;
      final i2 = mesh.indices[t * 3 + 2] * 3;

      final x0 = mesh.positions[i0],
          y0 = mesh.positions[i0 + 1],
          z0 = mesh.positions[i0 + 2];
      final x1 = mesh.positions[i1],
          y1 = mesh.positions[i1 + 1],
          z1 = mesh.positions[i1 + 2];
      final x2 = mesh.positions[i2],
          y2 = mesh.positions[i2 + 1],
          z2 = mesh.positions[i2 + 2];

      final ux = x1 - x0, uy = y1 - y0, uz = z1 - z0;
      final vx = x2 - x0, vy = y2 - y0, vz = z2 - z0;
      var nx = uy * vz - uz * vy;
      var ny = uz * vx - ux * vz;
      var nz = ux * vy - uy * vx;
      final nLen = math.sqrt(nx * nx + ny * ny + nz * nz);
      if (nLen > 1e-12) {
        nx /= nLen;
        ny /= nLen;
        nz /= nLen;
      }

      data.setFloat32(offset, nx, Endian.little);
      data.setFloat32(offset + 4, ny, Endian.little);
      data.setFloat32(offset + 8, nz, Endian.little);

      data.setFloat32(offset + 12, x0, Endian.little);
      data.setFloat32(offset + 16, y0, Endian.little);
      data.setFloat32(offset + 20, z0, Endian.little);

      data.setFloat32(offset + 24, x1, Endian.little);
      data.setFloat32(offset + 28, y1, Endian.little);
      data.setFloat32(offset + 32, z1, Endian.little);

      data.setFloat32(offset + 36, x2, Endian.little);
      data.setFloat32(offset + 40, y2, Endian.little);
      data.setFloat32(offset + 44, z2, Endian.little);

      data.setUint16(offset + 48, 0, Endian.little);
      offset += 50;
    }

    return data.buffer.asUint8List();
  }

  // ==================== 3. PLY (ASCII WITH RGB) ====================

  static String exportPly(VolumeResult result) {
    return _exportPlyFromMesh(_buildClosedDsmMesh(result));
  }

  static String _exportPlyFromMesh(_TriangleMesh mesh) {
    final sb = StringBuffer()
      ..writeln('ply')
      ..writeln('format ascii 1.0')
      ..writeln('comment Generated offline by 3DTARA')
      ..writeln('element vertex ${mesh.vertexCount}')
      ..writeln('property float x')
      ..writeln('property float y')
      ..writeln('property float z')
      ..writeln('property uchar red')
      ..writeln('property uchar green')
      ..writeln('property uchar blue')
      ..writeln('element face ${mesh.triangleCount}')
      ..writeln('property list uchar int vertex_indices')
      ..writeln('end_header');

    for (var i = 0; i < mesh.vertexCount; i++) {
      final x = mesh.positions[i * 3].toStringAsFixed(5);
      final y = mesh.positions[i * 3 + 1].toStringAsFixed(5);
      final z = mesh.positions[i * 3 + 2].toStringAsFixed(5);
      final r = mesh.colorsRgb[i * 3];
      final g = mesh.colorsRgb[i * 3 + 1];
      final b = mesh.colorsRgb[i * 3 + 2];
      sb.writeln('$x $y $z $r $g $b');
    }

    for (var t = 0; t < mesh.triangleCount; t++) {
      final a = mesh.indices[t * 3];
      final b = mesh.indices[t * 3 + 1];
      final c = mesh.indices[t * 3 + 2];
      sb.writeln('3 $a $b $c');
    }

    return sb.toString();
  }

  // ==================== 4. BINARY GLB (glTF 2.0) ====================

  static Uint8List exportGlb(VolumeResult result) {
    return _exportGlbFromMesh(_buildClosedDsmMesh(result));
  }

  static Uint8List _exportGlbFromMesh(_TriangleMesh mesh) {
    final vCount = mesh.vertexCount;
    final iCount = mesh.indices.length;

    // glTF Y-up koordinat sistemi: (x_glTF, y_glTF, z_glTF) = (x, z, -y)
    final posBytesLen = vCount * 3 * 4;
    final colBytesLen = vCount * 3 * 4;
    final idxBytesLen = iCount * 4;
    final rawBinLen = posBytesLen + colBytesLen + idxBytesLen;
    final paddedBinLen = (rawBinLen + 3) & ~3;

    final binData = ByteData(paddedBinLen);
    double minX = double.infinity, minY = double.infinity, minZ = double.infinity;
    double maxX = -double.infinity, maxY = -double.infinity, maxZ = -double.infinity;

    var off = 0;
    for (var i = 0; i < vCount; i++) {
      final x = mesh.positions[i * 3];
      final y = mesh.positions[i * 3 + 2]; // Z -> Y-up
      final z = -mesh.positions[i * 3 + 1]; // -Y -> Z
      if (x < minX) minX = x;
      if (y < minY) minY = y;
      if (z < minZ) minZ = z;
      if (x > maxX) maxX = x;
      if (y > maxY) maxY = y;
      if (z > maxZ) maxZ = z;
      binData.setFloat32(off, x, Endian.little);
      binData.setFloat32(off + 4, y, Endian.little);
      binData.setFloat32(off + 8, z, Endian.little);
      off += 12;
    }

    if (vCount == 0) {
      minX = minY = minZ = 0;
      maxX = maxY = maxZ = 0;
    }

    final colOffset = posBytesLen;
    off = colOffset;
    for (var i = 0; i < vCount; i++) {
      binData.setFloat32(off, mesh.colorsRgb[i * 3] / 255.0, Endian.little);
      binData.setFloat32(off + 4, mesh.colorsRgb[i * 3 + 1] / 255.0, Endian.little);
      binData.setFloat32(off + 8, mesh.colorsRgb[i * 3 + 2] / 255.0, Endian.little);
      off += 12;
    }

    final idxOffset = posBytesLen + colBytesLen;
    off = idxOffset;
    for (var i = 0; i < iCount; i++) {
      binData.setUint32(off, mesh.indices[i], Endian.little);
      off += 4;
    }

    final gltfJson = {
      'asset': {'version': '2.0', 'generator': '3DTARA Offline 3D Exporter'},
      'scene': 0,
      'scenes': [
        {
          'nodes': [0],
        },
      ],
      'nodes': [
        {'mesh': 0, 'name': '3DTARA_Model'},
      ],
      'materials': [
        {
          'name': 'SurfaceVertexColor',
          'doubleSided': true,
          'pbrMetallicRoughness': {
            'metallicFactor': 0.05,
            'roughnessFactor': 0.85,
          },
        },
      ],
      'meshes': [
        {
          'name': '3DTARA_Mesh',
          'primitives': [
            {
              'attributes': {'POSITION': 0, 'COLOR_0': 1},
              'indices': 2,
              'material': 0,
            },
          ],
        },
      ],
      'buffers': [
        {'byteLength': rawBinLen},
      ],
      'bufferViews': [
        {
          'buffer': 0,
          'byteOffset': 0,
          'byteLength': posBytesLen,
          'target': 34962,
        },
        {
          'buffer': 0,
          'byteOffset': colOffset,
          'byteLength': colBytesLen,
          'target': 34962,
        },
        {
          'buffer': 0,
          'byteOffset': idxOffset,
          'byteLength': idxBytesLen,
          'target': 34963,
        },
      ],
      'accessors': [
        {
          'bufferView': 0,
          'componentType': 5126,
          'count': vCount,
          'type': 'VEC3',
          'min': [minX, minY, minZ],
          'max': [maxX, maxY, maxZ],
        },
        {
          'bufferView': 1,
          'componentType': 5126,
          'count': vCount,
          'type': 'VEC3',
        },
        {
          'bufferView': 2,
          'componentType': 5125,
          'count': iCount,
          'type': 'SCALAR',
        },
      ],
    };

    final rawJsonBytes = utf8.encode(jsonEncode(gltfJson));
    final paddedJsonLen = (rawJsonBytes.length + 3) & ~3;

    final totalLength = 12 + 8 + paddedJsonLen + 8 + paddedBinLen;
    final out = Uint8List(totalLength);
    final header = ByteData.sublistView(out);

    // GLB Header (12 bytes)
    header.setUint32(0, 0x46546C67, Endian.little); // "glTF"
    header.setUint32(4, 2, Endian.little); // version 2
    header.setUint32(8, totalLength, Endian.little);

    // Chunk 0: JSON
    header.setUint32(12, paddedJsonLen, Endian.little);
    header.setUint32(16, 0x4E4F534A, Endian.little); // "JSON"
    out.setRange(20, 20 + rawJsonBytes.length, rawJsonBytes);
    for (var i = rawJsonBytes.length; i < paddedJsonLen; i++) {
      out[20 + i] = 0x20; // space padding per glTF 2.0 spec
    }

    // Chunk 1: BIN
    final binChunkStart = 20 + paddedJsonLen;
    header.setUint32(binChunkStart, paddedBinLen, Endian.little);
    header.setUint32(binChunkStart + 4, 0x004E4942, Endian.little); // "BIN\0"
    out.setRange(
      binChunkStart + 8,
      binChunkStart + 8 + paddedBinLen,
      binData.buffer.asUint8List(),
    );

    return out;
  }

  // ==================== 5. XYZ POINT CLOUD ====================

  static String exportXyz(
    VolumeResult result, {
    List<MeasuredPoint3D>? sourcePoints,
  }) {
    final sb = StringBuffer()
      ..writeln('# 3DTARA XYZ Point Cloud (X Y Z R G B in meters)');

    if (sourcePoints != null && sourcePoints.isNotEmpty) {
      for (final pt in sourcePoints) {
        final c = pt.colorArgb ?? 0xFFA6A8AD;
        final r = (c >> 16) & 0xFF;
        final g = (c >> 8) & 0xFF;
        final b = c & 0xFF;
        sb.writeln(
          '${pt.x.toStringAsFixed(5)} ${pt.y.toStringAsFixed(5)} ${pt.z.toStringAsFixed(5)} $r $g $b',
        );
      }
      return sb.toString();
    }

    for (final cell in result.cells) {
      if (!cell.insideToePolygon) continue;
      final rgb = _rgbForCell(cell, result.maxHeightMeters);
      sb.writeln(
        '${cell.centerX.toStringAsFixed(5)} ${cell.centerY.toStringAsFixed(5)} ${cell.surfaceZ.toStringAsFixed(5)} ${rgb.$1} ${rgb.$2} ${rgb.$3}',
      );
    }
    return sb.toString();
  }

  static String _exportXyzFromMesh(_TriangleMesh mesh) {
    final sb = StringBuffer()
      ..writeln('# 3DTARA Live 3D XYZ Point Cloud (X Y Z R G B in meters)');
    for (var i = 0; i < mesh.vertexCount; i++) {
      final x = mesh.positions[i * 3].toStringAsFixed(5);
      final y = mesh.positions[i * 3 + 1].toStringAsFixed(5);
      final z = mesh.positions[i * 3 + 2].toStringAsFixed(5);
      final r = mesh.colorsRgb[i * 3];
      final g = mesh.colorsRgb[i * 3 + 1];
      final b = mesh.colorsRgb[i * 3 + 2];
      sb.writeln('$x $y $z $r $g $b');
    }
    return sb.toString();
  }

  static _TriangleMesh _fromLiveMesh(LiveMesh3D liveMesh) {
    final colorsRgb = <int>[];
    for (final c in liveMesh.colorsArgb) {
      colorsRgb
        ..add((c >> 16) & 0xFF)
        ..add((c >> 8) & 0xFF)
        ..add(c & 0xFF);
    }
    return _TriangleMesh(
      positions: liveMesh.positions,
      colorsRgb: colorsRgb,
      indices: liveMesh.indices,
    );
  }

  // ==================== DSM KAPALI ÜÇGEN AĞI ÜRETECİ ====================

  static _TriangleMesh _buildClosedDsmMesh(VolumeResult result) {
    final rows = result.rows;
    final cols = result.cols;
    final positions = <double>[];
    final colorsRgb = <int>[];
    final indices = <int>[];

    final topIdx = List<int>.filled(rows * cols, -1);
    final baseIdx = List<int>.filled(rows * cols, -1);

    int addVertex(double x, double y, double z, (int, int, int) rgb) {
      final id = positions.length ~/ 3;
      positions
        ..add(x)
        ..add(y)
        ..add(z);
      colorsRgb
        ..add(rgb.$1)
        ..add(rgb.$2)
        ..add(rgb.$3);
      return id;
    }

    bool insideAt(int r, int c) {
      if (r < 0 || r >= rows || c < 0 || c >= cols) return false;
      return result.cells[r * cols + c].insideToePolygon;
    }

    for (var r = 0; r < rows; r++) {
      for (var c = 0; c < cols; c++) {
        final idx = r * cols + c;
        final cell = result.cells[idx];
        if (!cell.insideToePolygon) continue;
        final rgb = _rgbForCell(cell, result.maxHeightMeters);
        topIdx[idx] = addVertex(cell.centerX, cell.centerY, cell.surfaceZ, rgb);
        baseIdx[idx] = addVertex(
          cell.centerX,
          cell.centerY,
          cell.baseZ,
          (120, 124, 130),
        );
      }
    }

    void addQuad(int a, int b, int c, int d) {
      indices
        ..add(a)
        ..add(b)
        ..add(c)
        ..add(a)
        ..add(c)
        ..add(d);
    }

    // Üst yüzey ve taban dörtgenleri
    for (var r = 0; r < rows - 1; r++) {
      for (var c = 0; c < cols - 1; c++) {
        final i00 = r * cols + c;
        final i10 = r * cols + (c + 1);
        final i11 = (r + 1) * cols + (c + 1);
        final i01 = (r + 1) * cols + c;

        final t00 = topIdx[i00];
        final t10 = topIdx[i10];
        final t11 = topIdx[i11];
        final t01 = topIdx[i01];

        if (t00 >= 0 && t10 >= 0 && t11 >= 0 && t01 >= 0) {
          // Üst kabuk (+Z normali)
          addQuad(t00, t10, t11, t01);
          // Alt taban (-Z normali)
          addQuad(baseIdx[i00], baseIdx[i01], baseIdx[i11], baseIdx[i10]);
        } else {
          // Köşe sınırlarında 3 hücre doluysa tek üçgenle kenarı kapat
          final validTop = <int>[
            if (t00 >= 0) t00,
            if (t10 >= 0) t10,
            if (t11 >= 0) t11,
            if (t01 >= 0) t01,
          ];
          final validBase = <int>[
            if (t00 >= 0) baseIdx[i00],
            if (t10 >= 0) baseIdx[i10],
            if (t11 >= 0) baseIdx[i11],
            if (t01 >= 0) baseIdx[i01],
          ];
          if (validTop.length == 3) {
            indices
              ..add(validTop[0])
              ..add(validTop[1])
              ..add(validTop[2]);
            indices
              ..add(validBase[0])
              ..add(validBase[2])
              ..add(validBase[1]);
          }
        }
      }
    }

    // Yan etek duvarları (sınır kenarlarında üst ile tabanı kapat)
    for (var r = 0; r < rows; r++) {
      for (var c = 0; c < cols; c++) {
        final idx = r * cols + c;
        if (topIdx[idx] < 0) continue;

        // Yatay sınır kenarı (c -> c+1)
        if (c + 1 < cols && topIdx[idx + 1] >= 0) {
          if (!insideAt(r - 1, c) || !insideAt(r - 1, c + 1)) {
            addQuad(baseIdx[idx], baseIdx[idx + 1], topIdx[idx + 1], topIdx[idx]);
          }
          if (!insideAt(r + 1, c) || !insideAt(r + 1, c + 1)) {
            addQuad(topIdx[idx], topIdx[idx + 1], baseIdx[idx + 1], baseIdx[idx]);
          }
        }
        // Dikey sınır kenarı (r -> r+1)
        if (r + 1 < rows && topIdx[(r + 1) * cols + c] >= 0) {
          final nextIdx = (r + 1) * cols + c;
          if (!insideAt(r, c - 1) || !insideAt(r + 1, c - 1)) {
            addQuad(topIdx[idx], topIdx[nextIdx], baseIdx[nextIdx], baseIdx[idx]);
          }
          if (!insideAt(r, c + 1) || !insideAt(r + 1, c + 1)) {
            addQuad(baseIdx[idx], baseIdx[nextIdx], topIdx[nextIdx], topIdx[idx]);
          }
        }
      }
    }

    // Çok küçük/seyrek nokta durumunda en azından tek bir üçgen üret (sıfır yüzey olmasın)
    if (indices.isEmpty && positions.length >= 9) {
      indices
        ..add(0)
        ..add(1)
        ..add(2);
    }

    return _TriangleMesh(
      positions: positions,
      colorsRgb: colorsRgb,
      indices: indices,
    );
  }

  static (int, int, int) _rgbForCell(GridCell cell, double maxHeight) {
    final c = cell.colorArgb;
    if (c != null) {
      return ((c >> 16) & 0xFF, (c >> 8) & 0xFF, c & 0xFF);
    }
    final t = (cell.deltaH.abs() / math.max(0.02, maxHeight)).clamp(0.0, 1.0);
    final r = (95 + t * 145).round().clamp(0, 255);
    final g = (145 + (1.0 - (t - 0.5).abs() * 2) * 55).round().clamp(0, 255);
    final b = (180 - t * 120).round().clamp(0, 255);
    return (r, g, b);
  }
}
