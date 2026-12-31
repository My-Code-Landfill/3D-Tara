import 'dart:math' as math;
import 'dart:typed_data';

import '../models/geometry_types.dart';
import 'live_3d_reconstruction_engine.dart';

/// Nesne algılama ve kilitlenme aşaması (tarama öncesi + tarama sırası takip).
enum ObjectDetectionState {
  /// Kadrajda belirgin bir ön plan nesnesi aranıyor.
  searching,

  /// Nesne aday olarak bulundu, ardışık karelerde kararlılık doğrulanıyor.
  stabilizing,

  /// Nesne güvenle algılandı ve renk/konum modeli kilitlendi (taramaya hazır / takipli).
  locked,

  /// Kilitli nesne kadrajdan çıktı veya takip zayıfladı (3B füzyon geçici duraklatılır).
  trackingLost;

  bool get isLocked => this == ObjectDetectionState.locked;
}

/// Normalleştirilmiş 2B sınır kutusu (`[0..1]` görünür kamera koordinatları).
class NormalizedRect {
  final double left;
  final double top;
  final double right;
  final double bottom;

  const NormalizedRect({
    required this.left,
    required this.top,
    required this.right,
    required this.bottom,
  });

  double get width => math.max(0.0, right - left);
  double get height => math.max(0.0, bottom - top);
  double get area => width * height;
  double get centerX => (left + right) * 0.5;
  double get centerY => (top + bottom) * 0.5;

  /// İki kutu arasındaki kesişim/birleşim oranı (IoU, `0..1`).
  double iou(NormalizedRect other) {
    final ix0 = math.max(left, other.left);
    final iy0 = math.max(top, other.top);
    final ix1 = math.min(right, other.right);
    final iy1 = math.min(bottom, other.bottom);
    final iw = math.max(0.0, ix1 - ix0);
    final ih = math.max(0.0, iy1 - iy0);
    final inter = iw * ih;
    final union = area + other.area - inter;
    if (union <= 1e-9) return 0.0;
    return (inter / union).clamp(0.0, 1.0);
  }
}

/// Kilitlenen nesnenin CIE-Lab görünüm ve konum modeli.
///
/// Tarama başlamadan önce kararlı olarak kilitlenir; tarama boyunca yeni açılar
/// döndükçe ön plan renk prototipleri yumuşak EMA ile uyarlanır.
class LockedObjectModel {
  /// Nesneyi temsil eden K adet CIE-Lab renk kümesi merkezi `[L0,a0,b0, ...]`.
  final Float64List fgLabCenters;
  final int fgClusterCount;

  /// Arka planı (duvar/masa/zemin) temsil eden CIE-Lab renk kümesi merkezleri.
  final Float64List bgLabCenters;
  final int bgClusterCount;

  /// Son güvenilir normalleştirilmiş sınır kutusu.
  final NormalizedRect boundingBox;

  /// Son güvenilir normalleştirilmiş kütle merkezi.
  final Vec2 centroid;

  /// Nesnenin algılanan baskın RGB rengi (`0xFFRRGGBB`).
  final int dominantColorArgb;

  /// Arka planın başlangıç gürültü tabanı (Delta-E).
  final double bgNoiseFloor;

  const LockedObjectModel({
    required this.fgLabCenters,
    required this.fgClusterCount,
    required this.bgLabCenters,
    required this.bgClusterCount,
    required this.boundingBox,
    required this.centroid,
    required this.dominantColorArgb,
    required this.bgNoiseFloor,
  });
}

/// Tek kare nesne segmentasyonu ve takip çıktısı.
class ObjectDetectionResult {
  final LiveFrameSilhouette silhouette;
  final ObjectDetectionState state;

  /// Algılama güven skoru (`0.0..1.0`).
  final double confidence;

  /// Nesne kilitlenme ilerlemesi (`0.0..1.0`).
  final double lockProgress;

  /// Algılanan nesnenin normalleştirilmiş sınır kutusu (`hasObject == false` ise null).
  final NormalizedRect? boundingBox;

  /// Algılanan nesnenin normalleştirilmiş ağırlık merkezi.
  final Vec2 centroid;

  /// Segmentlenen ön plan piksellerinin baskın gerçek RGB rengi.
  final int dominantColorArgb;

  /// Kullanıcıya gösterilecek kısa Türkçe yönlendirme mesajı.
  final String statusHintTr;

  /// Kullanıcıya gösterilecek kısa İngilizce yönlendirme mesajı.
  final String statusHintEn;

  /// İkili ön plan maskesi (`width * height`, `0` veya `1`).
  final Uint8List mask;
  final int maskWidth;
  final int maskHeight;

  const ObjectDetectionResult({
    required this.silhouette,
    required this.state,
    required this.confidence,
    required this.lockProgress,
    required this.boundingBox,
    required this.centroid,
    required this.dominantColorArgb,
    required this.statusHintTr,
    required this.statusHintEn,
    required this.mask,
    required this.maskWidth,
    required this.maskHeight,
  });

  bool get hasObject => silhouette.hasObject;
  bool get isLocked => state == ObjectDetectionState.locked;
}

/// Gerçek zamanlı, %100 çevrimdışı ve deterministik Algısal CIE-Lab Nesne Segmentasyon Motoru.
///
/// Eski tek-eşikli RGB kenar farkı + sahte oval yedeklemesi yerine şu çok-katmanlı hattı kullanır:
/// 1. **CIE-Lab Algısal Renk Uzayı & Gölge Bastırma:** Parlaklık (`L*`) ile renk kromasını (`a*, b*`)
///    ayırır; masa üzerine düşen koyu gölgeleri (kroması sabit, yalnızca `L*` düşmüş) ön plandan eler.
/// 2. **Çok-Bölgeli Adaptif Arka Plan Modeli:** Çerçeve çevresinden deterministik K=6 Lab arka plan
///    prototipi + satır bazlı sol/sağ kenar prototipleri ve sahneye uyarlamalı gürültü tabanı çıkarır.
/// 3. **GrabCut-Benzeri Yinelemeli Ön/Arka Plan Modeli + Kenar Korumalı MRF Düzgünleştirme:**
///    Ön plan çekirdeğinden K=4 Lab nesne renk prototipi (veya kilitli `LockedObjectModel`) kurar,
///    log-olabilirlik oranı + Lab Sobel sınır enerjisi ile 2 geçişli Potts MRF gevşetmesi uygular.
/// 4. **2B Bağlantılı Bileşen Analizi (BFS) + İç Boşluk Doldurma:**
///    Arka plandaki raf, kablo, klavye gibi ayrı parçaları ve çerçeve kenarlarına taşan duvar/masa
///    bölgelerini eler; yalnızca ana nesneyi seçip iç parlama/etiket deliklerini doldurur.
/// 5. **Sıfır Sahte Nesne (No Fake Oval):** Boş masa veya düz duvarda asla uydurma oval üretmez;
///    dürüstçe `hasObject = false` döner.
class ObjectSegmentationEngine {
  static final Float64List _srgbToLinear = _buildSrgbLut();

  static Float64List _buildSrgbLut() {
    final lut = Float64List(256);
    for (var i = 0; i < 256; i++) {
      final v = i / 255.0;
      lut[i] = v <= 0.04045
          ? v / 12.92
          : math.pow((v + 0.055) / 1.055, 2.4).toDouble();
    }
    return lut;
  }

  /// Fast CIE-Lab dönüşümü (`L ∈ [0,100]`, `a,b ∈ [-128,127]`).
  static void rgbToLab(int r, int g, int b, Float64List out, int offset) {
    final rl = _srgbToLinear[r];
    final gl = _srgbToLinear[g];
    final bl = _srgbToLinear[b];

    // D65 referans beyazına normalize XYZ
    final x = (0.4124564 * rl + 0.3575761 * gl + 0.1804375 * bl) / 0.95047;
    final y = (0.2126729 * rl + 0.7151522 * gl + 0.0721750 * bl);
    final z = (0.0193339 * rl + 0.1191920 * gl + 0.9503041 * bl) / 1.08883;

    final fx = _labF(x);
    final fy = _labF(y);
    final fz = _labF(z);

    out[offset] = 116.0 * fy - 16.0;
    out[offset + 1] = 500.0 * (fx - fy);
    out[offset + 2] = 200.0 * (fy - fz);
  }

  static double _labF(double t) {
    return t > 0.008856
        ? math.pow(t, 1.0 / 3.0).toDouble()
        : (7.787 * t + 16.0 / 116.0);
  }

  /// Gölgeye dayanıklı algısal CIE-Lab uzaklığı.
  ///
  /// CIE-Lab'ın temel analitik özelliği: bir yüzey üzerine gölge düştüğünde `(X,Y,Z)`
  /// sabit bir `s` katsayısıyla çarpılır; bu da `(L* + 16)`, `a*` ve `b*` değerlerinin
  /// tamamını `s^(1/3)` oranında küçültür. Dolayısıyla:
  /// `ratio = (L* + 16) / (bgL* + 16)` için `(a* - bgA*·ratio, b* - bgB*·ratio) ≈ (0, 0)`
  /// ise piksel, renkli masa/zemin üzerindeki gerçek bir gölgedir ve ön plandan elenir.
  static double shadowAwareLabDist(
    double l,
    double a,
    double b,
    double bgL,
    double bgA,
    double bgB,
  ) {
    final dL = l - bgL;
    final dA = a - bgA;
    final dB = b - bgB;
    final chromaSq = dA * dA + dB * dB;

    // Masa/duvar üzerine düşen gölge testi (CIE-Lab ölçekli kroma değişmezliği)
    if (dL < -2.5 && bgL > 20.0 && l > bgL * 0.30) {
      final ratio = ((l + 16.0) / (bgL + 16.0)).clamp(0.35, 1.0);
      final resA = a - bgA * ratio;
      final resB = b - bgB * ratio;
      final resChromaSq = resA * resA + resB * resB;
      if (resChromaSq < 49.0) {
        const shadowLWeight = 0.20;
        final wL = dL * shadowLWeight;
        return math.sqrt(wL * wL + resChromaSq * 1.55);
      }
    }

    // Kromatik fark (renk değişimi) aydınlatma değişiminden biraz daha güvenilir
    return math.sqrt(dL * dL * 0.85 + chromaSq * 1.35);
  }

  /// Standart algısal Lab uzaklığı (ön plan renk eşleşmesi için).
  static double labDist(
    double l1,
    double a1,
    double b1,
    double l2,
    double a2,
    double b2,
  ) {
    final dL = l1 - l2;
    final dA = a1 - a2;
    final dB = b1 - b2;
    return math.sqrt(dL * dL * 0.72 + dA * dA * 1.3 + dB * dB * 1.3);
  }

  /// Tek bir karede tam segmentasyon yapar (isteğe bağlı odak noktası ve kilitli model ile).
  static ({
    LiveFrameSilhouette silhouette,
    double confidence,
    NormalizedRect? boundingBox,
    Vec2 centroid,
    int dominantColorArgb,
    Uint8List mask,
    Float64List fgLabCenters,
    int fgClusterCount,
    Float64List bgLabCenters,
    int bgClusterCount,
    double bgNoiseFloor,
  }) segmentFrame(
    LiveRgbFrame frame, {
    Vec2 focusPoint = const Vec2(0.5, 0.52),
    LockedObjectModel? lockedModel,
  }) {
    final w = frame.width;
    final h = frame.height;
    final n = w * h;
    final px = frame.argbPixels;

    if (w < 12 || h < 12 || px.length < n) {
      return _emptySegmentation(w, h, focusPoint);
    }

    // 1. Tüm kareyi algısal CIE-Lab uzayına çevir + 3x3 hafif uzamsal gürültü azaltma
    final rawLab = Float64List(n * 3);
    for (var i = 0; i < n; i++) {
      final c = px[i];
      rgbToLab((c >> 16) & 0xFF, (c >> 8) & 0xFF, c & 0xFF, rawLab, i * 3);
    }

    // Hafif 3x3 çekirdek (merkez=4, 4-komşu=1, toplam=8) -> kamera sensör beneklenmesini siler
    final lab = Float64List(n * 3);
    for (var y = 0; y < h; y++) {
      final yUp = y > 0 ? y - 1 : 0;
      final yDn = y < h - 1 ? y + 1 : h - 1;
      for (var x = 0; x < w; x++) {
        final xLt = x > 0 ? x - 1 : 0;
        final xRt = x < w - 1 ? x + 1 : w - 1;
        final cOff = (y * w + x) * 3;
        final uOff = (yUp * w + x) * 3;
        final dOff = (yDn * w + x) * 3;
        final lOff = (y * w + xLt) * 3;
        final rOff = (y * w + xRt) * 3;
        for (var ch = 0; ch < 3; ch++) {
          lab[cOff + ch] = (rawLab[cOff + ch] * 4.0 +
                  rawLab[uOff + ch] +
                  rawLab[dOff + ch] +
                  rawLab[lOff + ch] +
                  rawLab[rOff + ch]) *
              0.125;
        }
      }
    }

    // 2. Çerçeve çevresinden (üst, sol, sağ, alt köşeler) arka plan örneklerini topla
    final borderSamples = <int>[];
    final topRows = math.max(2, (h * 0.08).round());
    final sideCols = math.max(2, (w * 0.08).round());
    final botRows = math.max(2, (h * 0.07).round());

    for (var y = 0; y < h; y++) {
      for (var x = 0; x < w; x++) {
        final isTop = y < topRows;
        final isSide = x < sideCols || x >= w - sideCols;
        final isBotCorner = y >= h - botRows && (x < w * 0.25 || x >= w * 0.75);
        if (isTop || isSide || isBotCorner) {
          borderSamples.add(y * w + x);
        }
      }
    }

    // Deterministik K=6 arka plan Lab prototipleri (duvar + masa + gölge/zemin katmanlarını ayrı tutar)
    final bgClusters = _clusterLabPixels(lab, borderSamples, 6);
    final bgCenters = bgClusters.centers;
    final bgK = bgClusters.count;

    // Satır bazlı sol ve sağ kenar Lab ortalamaları (yatay duvar/masa geçişine duyarlı)
    final rowLeftLab = Float64List(h * 3);
    final rowRightLab = Float64List(h * 3);
    final bw = math.max(2, math.min(4, sideCols));
    for (var y = 0; y < h; y++) {
      double lL = 0, lA = 0, lB = 0;
      double rL = 0, rA = 0, rB = 0;
      for (var bx = 0; bx < bw; bx++) {
        final lo = (y * w + bx) * 3;
        lL += lab[lo];
        lA += lab[lo + 1];
        lB += lab[lo + 2];
        final ro = (y * w + (w - 1 - bx)) * 3;
        rL += lab[ro];
        rA += lab[ro + 1];
        rB += lab[ro + 2];
      }
      final inv = 1.0 / bw;
      rowLeftLab[y * 3] = lL * inv;
      rowLeftLab[y * 3 + 1] = lA * inv;
      rowLeftLab[y * 3 + 2] = lB * inv;
      rowRightLab[y * 3] = rL * inv;
      rowRightLab[y * 3 + 1] = rA * inv;
      rowRightLab[y * 3 + 2] = rB * inv;
    }

    // 3. Her pikselin gölge-bastırmalı arka plan uzaklığı (dBg) ve Lab kenar gradyanı (edgeMag)
    final dBg = Float64List(n);
    final edgeMag = Float64List(n);

    double minDistToBg(int idx, int y) {
      final o = idx * 3;
      final l = lab[o];
      final a = lab[o + 1];
      final b = lab[o + 2];

      double best = double.infinity;
      // Global K=6 çerçeve prototipleri
      for (var k = 0; k < bgK; k++) {
        final ko = k * 3;
        final d = shadowAwareLabDist(
          l,
          a,
          b,
          bgCenters[ko],
          bgCenters[ko + 1],
          bgCenters[ko + 2],
        );
        if (d < best) best = d;
      }
      // Satır bazlı sol/sağ kenar prototipleri
      final ro = y * 3;
      final dLft = shadowAwareLabDist(
        l,
        a,
        b,
        rowLeftLab[ro],
        rowLeftLab[ro + 1],
        rowLeftLab[ro + 2],
      );
      if (dLft < best) best = dLft;
      final dRgt = shadowAwareLabDist(
        l,
        a,
        b,
        rowRightLab[ro],
        rowRightLab[ro + 1],
        rowRightLab[ro + 2],
      );
      if (dRgt < best) best = dRgt;

      // Kilitli arka plan prototipleri varsa hafifçe harmanla (tarama sırasında ani duvar değişimine direnç)
      if (lockedModel != null && lockedModel.bgClusterCount > 0) {
        double lockedBest = double.infinity;
        for (var k = 0; k < lockedModel.bgClusterCount; k++) {
          final ko = k * 3;
          final d = shadowAwareLabDist(
            l,
            a,
            b,
            lockedModel.bgLabCenters[ko],
            lockedModel.bgLabCenters[ko + 1],
            lockedModel.bgLabCenters[ko + 2],
          );
          if (d < lockedBest) lockedBest = d;
        }
        best = math.min(best, lockedBest * 1.08);
      }

      return best;
    }

    for (var y = 0; y < h; y++) {
      for (var x = 0; x < w; x++) {
        final idx = y * w + x;
        dBg[idx] = minDistToBg(idx, y);
      }
    }

    // Lab Sobel gradyan büyüklüğü (hem parlaklık hem renk kenarlarını yakalar)
    for (var y = 1; y < h - 1; y++) {
      for (var x = 1; x < w - 1; x++) {
        final idx = y * w + x;
        final lo = (idx - 1) * 3;
        final ro = (idx + 1) * 3;
        final uo = (idx - w) * 3;
        final doff = (idx + w) * 3;

        final gxL = lab[ro] - lab[lo];
        final gyL = lab[doff] - lab[uo];
        final gxA = lab[ro + 1] - lab[lo + 1];
        final gyA = lab[doff + 1] - lab[uo + 1];
        final gxB = lab[ro + 2] - lab[lo + 2];
        final gyB = lab[doff + 2] - lab[uo + 2];

        final gSq = gxL * gxL +
            gyL * gyL +
            (gxA * gxA + gyA * gyA + gxB * gxB + gyB * gyB) * 1.25;
        edgeMag[idx] = math.sqrt(gSq) * 0.5;
      }
    }

    // 4. Sahneye uyarlamalı arka plan gürültü tabanı (çerçeve piksellerinin 85. yüzdeliği)
    final borderDists = List<double>.generate(
      borderSamples.length,
      (i) => dBg[borderSamples[i]],
    )..sort();
    final bgNoise = borderDists.isNotEmpty
        ? borderDists[(borderDists.length * 0.85).floor().clamp(0, borderDists.length - 1)]
        : 6.0;
    final adaptiveThresh = math.max(13.5, bgNoise * 1.48 + 7.5);

    // Odak noktası (kilitli takip varsa son kütle merkezini kullan)
    final fx = (lockedModel?.centroid.x ?? focusPoint.x).clamp(0.15, 0.85);
    final fy = (lockedModel?.centroid.y ?? focusPoint.y).clamp(0.15, 0.85);

    // 5. Geçiş 1: Başlangıç ön plan çekirdek maskesi
    final probMask = Uint8List(n);
    final fgCorePixels = <int>[];
    final invW = 1.0 / math.max(1, w - 1);
    final invH = 1.0 / math.max(1, h - 1);

    for (var y = 1; y < h - 1; y++) {
      final ny = y * invH;
      final dyF = (ny - fy) / 0.44;
      for (var x = 1; x < w - 1; x++) {
        final nx = x * invW;
        final dxF = (nx - fx) / 0.40;
        final r2 = dxF * dxF + dyF * dyF;
        if (r2 > 1.35) continue;

        final idx = y * w + x;
        final spatialPrior = math.exp(-0.75 * r2); // 0.36..1.0

        double score = dBg[idx] + edgeMag[idx] * 0.28;
        if (lockedModel != null && lockedModel.fgClusterCount > 0) {
          final dFg = _minLabDistToClusters(
            lab,
            idx,
            lockedModel.fgLabCenters,
            lockedModel.fgClusterCount,
          );
          // Kilitli nesne renk modeline yakınlık desteği
          if (dFg < 24.0 && dBg[idx] > adaptiveThresh * 0.55) {
            score += (24.0 - dFg) * 0.55;
          }
        }

        final localThresh = adaptiveThresh * (1.16 - 0.28 * spatialPrior);
        if (score > localThresh) {
          probMask[idx] = 1;
          if (r2 < 0.72 && dBg[idx] > adaptiveThresh * 0.92) {
            fgCorePixels.add(idx);
          }
        }
      }
    }

    // 6. Geçiş 2 (GrabCut-lite): Ön plan renk prototipleri çıkar & kenar-korumalı MRF iyileştirme
    Float64List fgCenters;
    int fgK;
    if (fgCorePixels.length >= 16) {
      final fgClusters = _clusterLabPixels(lab, fgCorePixels, 4);
      fgCenters = fgClusters.centers;
      fgK = fgClusters.count;

      // Kilitli model varsa mevcut nesne prototipleriyle yumuşak birleştir
      if (lockedModel != null && lockedModel.fgClusterCount > 0) {
        final combined = Float64List((fgK + lockedModel.fgClusterCount) * 3);
        for (var i = 0; i < fgK * 3; i++) {
          combined[i] = fgCenters[i];
        }
        for (var i = 0; i < lockedModel.fgClusterCount * 3; i++) {
          combined[fgK * 3 + i] = lockedModel.fgLabCenters[i];
        }
        fgCenters = combined;
        fgK = fgK + lockedModel.fgClusterCount;
      }
    } else if (lockedModel != null && lockedModel.fgClusterCount > 0) {
      fgCenters = lockedModel.fgLabCenters;
      fgK = lockedModel.fgClusterCount;
    } else {
      fgCenters = Float64List(0);
      fgK = 0;
    }

    // Piksel başına ön plan vs arka plan log-olabilirlik alanı (GrabCut unary terimi)
    final unary = Float64List(n);
    for (var y = 1; y < h - 1; y++) {
      final ny = y * invH;
      final dyF = (ny - fy) / 0.46;
      for (var x = 1; x < w - 1; x++) {
        final nx = x * invW;
        final dxF = (nx - fx) / 0.42;
        final r2 = dxF * dxF + dyF * dyF;
        final idx = y * w + x;

        if (r2 > 1.45) {
          unary[idx] = -25.0;
          continue;
        }

        final bgD = dBg[idx];
        final spatialBias = (math.exp(-0.8 * r2) - 0.42) * 5.0;

        if (fgK > 0) {
          final fgD = _minLabDistToClusters(lab, idx, fgCenters, fgK);
          // Arka plandan uzak + ön plana yakın => pozitif unary
          final likelihood = (bgD - adaptiveThresh * 0.88) +
              (adaptiveThresh * 0.65 - fgD) * 0.55 +
              spatialBias;
          // Arka plana çok yakın bir piksel (dBg < bgNoise * 1.15) kesin arka plandır
          if (bgD < math.max(9.0, bgNoise * 1.18)) {
            unary[idx] = -18.0;
          } else {
            unary[idx] = likelihood;
          }
        } else {
          unary[idx] = (bgD - adaptiveThresh) + spatialBias;
        }
      }
    }

    // Kenar-korumalı Potts MRF (Iterated Conditional Modes — 2 hızlı geçiş)
    var curMask = Uint8List.fromList(probMask);
    final nextMask = Uint8List(n);
    const beta = 6.5; // Uzamsal pürüzsüzlük ağırlığı
    const edgeSigmaSq = 180.0; // Kenar kontrast sönümleme katsayısı

    for (var iter = 0; iter < 2; iter++) {
      nextMask.fillRange(0, n, 0);
      for (var y = 1; y < h - 1; y++) {
        for (var x = 1; x < w - 1; x++) {
          final idx = y * w + x;
          final o = idx * 3;
          final l0 = lab[o];
          final a0 = lab[o + 1];
          final b0 = lab[o + 2];

          double pairSum = 0.0;
          for (final nIdx in [idx - 1, idx + 1, idx - w, idx + w]) {
            final no = nIdx * 3;
            final dl = l0 - lab[no];
            final da = a0 - lab[no + 1];
            final db = b0 - lab[no + 2];
            final distSq = dl * dl + da * da + db * db;
            // Benzer renkli komşular güçlü bağlanır; keskin nesne kenarından kopar!
            final wPair = math.exp(-distSq / edgeSigmaSq);
            pairSum += (curMask[nIdx] == 1 ? 1.0 : -1.0) * wPair;
          }

          final energy = unary[idx] + beta * pairSum;
          nextMask[idx] = energy > 0.0 ? 1 : 0;
        }
      }
      final tmp = curMask;
      curMask = Uint8List.fromList(nextMask);
      nextMask.setAll(0, tmp);
    }

    // 7. 2B Bağlantılı Bileşen Analizi (BFS) -> Yalnızca en iyi ana nesne bileşenini seç!
    final isolated = _isolatePrimaryComponent(
      curMask,
      dBg,
      w,
      h,
      fx,
      fy,
      lockedBox: lockedModel?.boundingBox,
    );

    if (isolated.pixelCount == 0) {
      return _emptySegmentation(
        w,
        h,
        focusPoint,
        bgCenters: bgCenters,
        bgK: bgK,
        bgNoise: bgNoise,
      );
    }

    // 8. İç boşluk doldurma (parlama/etiket deliklerini dıştan BFS ile kapat) + morfolojik temizlik
    final filled = _fillInteriorHoles(isolated.mask, w, h);
    final finalMask = _morphClean(filled, w, h);

    // 9. Nihai maske istatistikleri, güven skoru ve satır bazlı siluet çıkarımı
    final rowLeft = List<double>.filled(h, 0.5);
    final rowRight = List<double>.filled(h, 0.5);
    final rowValid = List<bool>.filled(h, false);
    int topRow = h;
    int bottomRow = -1;
    int minX = w;
    int maxX = -1;
    int fgCount = 0;
    double sumX = 0.0;
    double sumY = 0.0;
    double contrastSum = 0.0;
    double boundaryEdgeSum = 0.0;
    int boundaryCount = 0;
    int rSum = 0, gSum = 0, bSum = 0;
    final finalFgIndices = <int>[];

    for (var y = 1; y < h - 1; y++) {
      int rLeft = -1;
      int rRight = -1;
      for (var x = 1; x < w - 1; x++) {
        final idx = y * w + x;
        if (finalMask[idx] == 1) {
          if (rLeft < 0) rLeft = x;
          rRight = x;
          fgCount++;
          sumX += x;
          sumY += y;
          contrastSum += dBg[idx];
          if (x < minX) minX = x;
          if (x > maxX) maxX = x;

          final c = px[idx];
          rSum += (c >> 16) & 0xFF;
          gSum += (c >> 8) & 0xFF;
          bSum += c & 0xFF;
          finalFgIndices.add(idx);

          // Sınır pikseli kenar keskinliği ölçümü
          if (finalMask[idx - 1] == 0 ||
              finalMask[idx + 1] == 0 ||
              finalMask[idx - w] == 0 ||
              finalMask[idx + w] == 0) {
            boundaryEdgeSum += edgeMag[idx];
            boundaryCount++;
          }
        }
      }
      if (rLeft >= 0 && rRight - rLeft >= 2) {
        rowLeft[y] = rLeft * invW;
        rowRight[y] = rRight * invW;
        rowValid[y] = true;
        if (y < topRow) topRow = y;
        if (y > bottomRow) bottomRow = y;
      }
    }

    final fgRatio = fgCount / math.max(1, n);
    if (fgCount < (n * 0.020) ||
        fgRatio > 0.74 ||
        bottomRow <= topRow + 4 ||
        maxX <= minX + 3) {
      return _emptySegmentation(
        w,
        h,
        focusPoint,
        bgCenters: bgCenters,
        bgK: bgK,
        bgNoise: bgNoise,
      );
    }

    // 3-satır dikey medyan yumuşatma (siluet kenarındaki tek piksellik çıkıntıları kes)
    if (bottomRow > topRow + 4) {
      final smL = List<double>.from(rowLeft);
      final smR = List<double>.from(rowRight);
      for (var y = topRow + 1; y < bottomRow; y++) {
        if (!rowValid[y] || !rowValid[y - 1] || !rowValid[y + 1]) continue;
        smL[y] = _median3(rowLeft[y - 1], rowLeft[y], rowLeft[y + 1]);
        smR[y] = _median3(rowRight[y - 1], rowRight[y], rowRight[y + 1]);
      }
      for (var y = topRow + 1; y < bottomRow; y++) {
        rowLeft[y] = smL[y];
        rowRight[y] = smR[y];
      }
    }

    // Güven skoru bileşenleri (0..1):
    // (a) Arka plandan ayrışma (Delta-E / adaptiveThresh)
    final meanContrast = contrastSum / math.max(1, fgCount);
    final contrastScore =
        ((meanContrast - adaptiveThresh * 0.75) / (adaptiveThresh * 1.25))
            .clamp(0.0, 1.0);

    // (b) Sınır kenar belirginliği
    final meanBoundaryEdge = boundaryEdgeSum / math.max(1, boundaryCount);
    final edgeScore = (meanBoundaryEdge / 18.0).clamp(0.0, 1.0);

    // (c) Doluluk / kompaktlık (dağınık gürültü değil, bütün bir nesne mi?)
    final bboxAreaPx = math.max(1, (maxX - minX + 1) * (bottomRow - topRow + 1));
    final solidity = (fgCount / bboxAreaPx).clamp(0.0, 1.0);
    final solidityScore = ((solidity - 0.25) / 0.50).clamp(0.0, 1.0);

    // (d) Çerçeve kenar taşma cezası (3+ kenara değen kütle genelde arka plandır)
    int touchedBorders = 0;
    if (minX <= 2) touchedBorders++;
    if (maxX >= w - 3) touchedBorders++;
    if (topRow <= 2) touchedBorders++;
    if (bottomRow >= h - 3) touchedBorders++;
    final borderFactor = touchedBorders >= 3
        ? 0.20
        : (touchedBorders == 2 ? 0.72 : 1.0);

    final confidence = ((0.52 * contrastScore +
                0.24 * edgeScore +
                0.24 * solidityScore) *
            borderFactor)
        .clamp(0.0, 1.0);

    if (confidence < 0.26) {
      return _emptySegmentation(
        w,
        h,
        focusPoint,
        bgCenters: bgCenters,
        bgK: bgK,
        bgNoise: bgNoise,
      );
    }

    final centroid = Vec2(
      (sumX / fgCount) * invW,
      (sumY / fgCount) * invH,
    );
    final bbox = NormalizedRect(
      left: minX * invW,
      top: topRow * invH,
      right: maxX * invW,
      bottom: bottomRow * invH,
    );
    final dominantColor = (0xFF << 24) |
        ((rSum ~/ fgCount).clamp(15, 245) << 16) |
        ((gSum ~/ fgCount).clamp(15, 245) << 8) |
        (bSum ~/ fgCount).clamp(15, 245);

    // Nihai ön plan piksellerinden temiz K=4 Lab renk prototipleri çıkar (kilit modeli için)
    final finalFgClusters = _clusterLabPixels(lab, finalFgIndices, 4);

    final silhouette = LiveFrameSilhouette(
      rowLeftNorm: rowLeft,
      rowRightNorm: rowRight,
      rowValid: rowValid,
      topRow: topRow,
      bottomRow: bottomRow,
      foregroundRatio: fgRatio,
      confidence: confidence,
      centerXNorm: centroid.x,
      centerYNorm: centroid.y,
    );

    return (
      silhouette: silhouette,
      confidence: confidence,
      boundingBox: bbox,
      centroid: centroid,
      dominantColorArgb: dominantColor,
      mask: finalMask,
      fgLabCenters: finalFgClusters.centers,
      fgClusterCount: finalFgClusters.count,
      bgLabCenters: bgCenters,
      bgClusterCount: bgK,
      bgNoiseFloor: bgNoise,
    );
  }

  static ({
    LiveFrameSilhouette silhouette,
    double confidence,
    NormalizedRect? boundingBox,
    Vec2 centroid,
    int dominantColorArgb,
    Uint8List mask,
    Float64List fgLabCenters,
    int fgClusterCount,
    Float64List bgLabCenters,
    int bgClusterCount,
    double bgNoiseFloor,
  }) _emptySegmentation(
    int w,
    int h,
    Vec2 focusPoint, {
    Float64List? bgCenters,
    int bgK = 0,
    double bgNoise = 8.0,
  }) {
    return (
      silhouette: LiveFrameSilhouette(
        rowLeftNorm: List<double>.filled(math.max(0, h), 0.5),
        rowRightNorm: List<double>.filled(math.max(0, h), 0.5),
        rowValid: List<bool>.filled(math.max(0, h), false),
        topRow: 0,
        bottomRow: 0,
        foregroundRatio: 0.0,
        confidence: 0.0,
        centerXNorm: focusPoint.x,
        centerYNorm: focusPoint.y,
      ),
      confidence: 0.0,
      boundingBox: null,
      centroid: focusPoint,
      dominantColorArgb: 0xFF8C847A,
      mask: Uint8List(math.max(0, w * h)),
      fgLabCenters: Float64List(0),
      fgClusterCount: 0,
      bgLabCenters: bgCenters ?? Float64List(0),
      bgClusterCount: bgK,
      bgNoiseFloor: bgNoise,
    );
  }

  /// Deterministik en-uzak-nokta başlangıçlı + 2 geçişli k-means Lab kümeleyici.
  static ({Float64List centers, int count}) _clusterLabPixels(
    Float64List lab,
    List<int> indices,
    int maxK,
  ) {
    if (indices.isEmpty) {
      return (centers: Float64List(0), count: 0);
    }

    // Büyük piksel listelerini deterministik sabit adımla ~240 örneğe indir (hız için)
    final step = math.max(1, indices.length ~/ 240);
    final sampled = <int>[];
    for (var i = 0; i < indices.length; i += step) {
      sampled.add(indices[i]);
    }

    final k = math.min(maxK, sampled.length);
    final centers = Float64List(k * 3);

    // İlk merkez: ortalama Lab değerine en yakın piksel
    double mL = 0, mA = 0, mB = 0;
    for (final idx in sampled) {
      final o = idx * 3;
      mL += lab[o];
      mA += lab[o + 1];
      mB += lab[o + 2];
    }
    mL /= sampled.length;
    mA /= sampled.length;
    mB /= sampled.length;

    int firstIdx = sampled.first;
    double bestStartD = double.infinity;
    for (final idx in sampled) {
      final o = idx * 3;
      final d = (lab[o] - mL) * (lab[o] - mL) +
          (lab[o + 1] - mA) * (lab[o + 1] - mA) +
          (lab[o + 2] - mB) * (lab[o + 2] - mB);
      if (d < bestStartD) {
        bestStartD = d;
        firstIdx = idx;
      }
    }
    centers[0] = lab[firstIdx * 3];
    centers[1] = lab[firstIdx * 3 + 1];
    centers[2] = lab[firstIdx * 3 + 2];

    // Kalan merkezler: mevcut merkezlere en uzak örnek (farthest-point deterministic seeding)
    int actualK = 1;
    while (actualK < k) {
      int farthest = -1;
      double farthestDistSq = 0.0;
      for (final idx in sampled) {
        final o = idx * 3;
        double minD = double.infinity;
        for (var c = 0; c < actualK; c++) {
          final co = c * 3;
          final dL = lab[o] - centers[co];
          final dA = lab[o + 1] - centers[co + 1];
          final dB = lab[o + 2] - centers[co + 2];
          final dSq = dL * dL + dA * dA + dB * dB;
          if (dSq < minD) minD = dSq;
        }
        if (minD > farthestDistSq) {
          farthestDistSq = minD;
          farthest = idx;
        }
      }
      // Yeni küme mevcutlardan çok farklı değilse dur (gereksiz bölme yapma)
      if (farthest < 0 || farthestDistSq < 64.0) break;
      final fo = farthest * 3;
      centers[actualK * 3] = lab[fo];
      centers[actualK * 3 + 1] = lab[fo + 1];
      centers[actualK * 3 + 2] = lab[fo + 2];
      actualK++;
    }

    // 2 k-means iyileştirme adımı
    final sumL = Float64List(actualK);
    final sumA = Float64List(actualK);
    final sumB = Float64List(actualK);
    final counts = Int32List(actualK);

    for (var iter = 0; iter < 2; iter++) {
      sumL.fillRange(0, actualK, 0.0);
      sumA.fillRange(0, actualK, 0.0);
      sumB.fillRange(0, actualK, 0.0);
      counts.fillRange(0, actualK, 0);

      for (final idx in sampled) {
        final o = idx * 3;
        final l = lab[o];
        final a = lab[o + 1];
        final b = lab[o + 2];
        int bestC = 0;
        double bestD = double.infinity;
        for (var c = 0; c < actualK; c++) {
          final co = c * 3;
          final dL = l - centers[co];
          final dA = a - centers[co + 1];
          final dB = b - centers[co + 2];
          final dSq = dL * dL + dA * dA + dB * dB;
          if (dSq < bestD) {
            bestD = dSq;
            bestC = c;
          }
        }
        sumL[bestC] += l;
        sumA[bestC] += a;
        sumB[bestC] += b;
        counts[bestC]++;
      }

      for (var c = 0; c < actualK; c++) {
        if (counts[c] > 0) {
          final inv = 1.0 / counts[c];
          centers[c * 3] = sumL[c] * inv;
          centers[c * 3 + 1] = sumA[c] * inv;
          centers[c * 3 + 2] = sumB[c] * inv;
        }
      }
    }

    return (centers: centers, count: actualK);
  }

  static double _minLabDistToClusters(
    Float64List lab,
    int idx,
    Float64List centers,
    int k,
  ) {
    final o = idx * 3;
    final l = lab[o];
    final a = lab[o + 1];
    final b = lab[o + 2];
    double best = double.infinity;
    for (var c = 0; c < k; c++) {
      final co = c * 3;
      final d = labDist(l, a, b, centers[co], centers[co + 1], centers[co + 2]);
      if (d < best) best = d;
    }
    return best;
  }

  /// 2B 4-komşulu bağlantılı bileşen etiketleme (BFS) ve en iyi ana nesne bileşenini seçme.
  static ({Uint8List mask, int pixelCount}) _isolatePrimaryComponent(
    Uint8List mask,
    Float64List dBg,
    int w,
    int h,
    double focusX,
    double focusY, {
    NormalizedRect? lockedBox,
  }) {
    final n = w * h;
    final labels = Int32List(n);
    final queue = Int32List(n);
    final invW = 1.0 / math.max(1, w - 1);
    final invH = 1.0 / math.max(1, h - 1);

    int nextLabel = 0;
    int bestLabel = 0;
    int bestPixels = 0;
    double bestScore = -1.0;

    for (var start = 0; start < n; start++) {
      if (mask[start] == 0 || labels[start] != 0) continue;
      nextLabel++;
      var head = 0;
      var tail = 0;
      queue[tail++] = start;
      labels[start] = nextLabel;

      int count = 0;
      double sumX = 0.0;
      double sumY = 0.0;
      double contrastSum = 0.0;
      int minX = w, maxX = -1, minY = h, maxY = -1;

      while (head < tail) {
        final cur = queue[head++];
        final cx = cur % w;
        final cy = cur ~/ w;
        count++;
        sumX += cx;
        sumY += cy;
        contrastSum += dBg[cur];
        if (cx < minX) minX = cx;
        if (cx > maxX) maxX = cx;
        if (cy < minY) minY = cy;
        if (cy > maxY) maxY = cy;

        if (cx > 0) {
          final nb = cur - 1;
          if (mask[nb] == 1 && labels[nb] == 0) {
            labels[nb] = nextLabel;
            queue[tail++] = nb;
          }
        }
        if (cx + 1 < w) {
          final nb = cur + 1;
          if (mask[nb] == 1 && labels[nb] == 0) {
            labels[nb] = nextLabel;
            queue[tail++] = nb;
          }
        }
        if (cy > 0) {
          final nb = cur - w;
          if (mask[nb] == 1 && labels[nb] == 0) {
            labels[nb] = nextLabel;
            queue[tail++] = nb;
          }
        }
        if (cy + 1 < h) {
          final nb = cur + w;
          if (mask[nb] == 1 && labels[nb] == 0) {
            labels[nb] = nextLabel;
            queue[tail++] = nb;
          }
        }
      }

      // Çok küçük gürültü parçacıklarını veya neredeyse tüm ekranı kaplayan arka planı ele
      final areaRatio = count / n;
      if (areaRatio < 0.015 || areaRatio > 0.76) continue;

      final meanX = (sumX / count) * invW;
      final meanY = (sumY / count) * invH;
      final distToFocus = math.sqrt(
        (meanX - focusX) * (meanX - focusX) +
            (meanY - focusY) * (meanY - focusY),
      );

      // Odak noktası bileşenin sınır kutusu içindeyse ekstra ödül
      final box = NormalizedRect(
        left: minX * invW,
        top: minY * invH,
        right: maxX * invW,
        bottom: maxY * invH,
      );
      final containsFocus = focusX >= box.left - 0.05 &&
          focusX <= box.right + 0.05 &&
          focusY >= box.top - 0.05 &&
          focusY <= box.bottom + 0.05;

      // Kenarlara taşma cezası (3+ kenara değen bölge genelde duvar/masa arka planıdır)
      int touchedBorders = 0;
      if (minX <= 1) touchedBorders++;
      if (maxX >= w - 2) touchedBorders++;
      if (minY <= 1) touchedBorders++;
      if (maxY >= h - 2) touchedBorders++;
      final borderPenalty = touchedBorders >= 3
          ? 0.15
          : (touchedBorders == 2 ? 0.65 : 1.0);

      final iouBonus = lockedBox != null ? (1.0 + 1.4 * box.iou(lockedBox)) : 1.0;
      final focusWeight =
          (containsFocus ? 1.45 : 1.0) * math.exp(-2.8 * distToFocus * distToFocus);
      final meanContrast = contrastSum / count;

      // Alanı karekök ile ölçekle (büyük arka plan lekeleri küçük net nesneyi ezmesin)
      final score =
          math.sqrt(count) * meanContrast * focusWeight * borderPenalty * iouBonus;
      if (score > bestScore) {
        bestScore = score;
        bestLabel = nextLabel;
        bestPixels = count;
      }
    }

    final out = Uint8List(n);
    if (bestLabel == 0) {
      return (mask: out, pixelCount: 0);
    }
    for (var i = 0; i < n; i++) {
      if (labels[i] == bestLabel) out[i] = 1;
    }
    return (mask: out, pixelCount: bestPixels);
  }

  /// Çerçeve dışından 0-piksellerine BFS yaparak nesnenin içindeki kapalı delikleri (parlama/etiket) doldurur.
  static Uint8List _fillInteriorHoles(Uint8List mask, int w, int h) {
    final n = w * h;
    final outside = Uint8List(n);
    final queue = Int32List(n);
    var head = 0;
    var tail = 0;

    void trySeed(int idx) {
      if (mask[idx] == 0 && outside[idx] == 0) {
        outside[idx] = 1;
        queue[tail++] = idx;
      }
    }

    for (var x = 0; x < w; x++) {
      trySeed(x);
      trySeed((h - 1) * w + x);
    }
    for (var y = 0; y < h; y++) {
      trySeed(y * w);
      trySeed(y * w + (w - 1));
    }

    while (head < tail) {
      final cur = queue[head++];
      final cx = cur % w;
      final cy = cur ~/ w;
      if (cx > 0) trySeed(cur - 1);
      if (cx + 1 < w) trySeed(cur + 1);
      if (cy > 0) trySeed(cur - w);
      if (cy + 1 < h) trySeed(cur + w);
    }

    final filled = Uint8List(n);
    for (var i = 0; i < n; i++) {
      filled[i] = outside[i] == 0 ? 1 : 0;
    }
    return filled;
  }

  /// 3x3 morfolojik çoğunluk temizliği (tek piksel çıkıntılarını ve mikro çentikleri düzeltir).
  static Uint8List _morphClean(Uint8List mask, int w, int h) {
    final out = Uint8List(w * h);
    for (var y = 1; y < h - 1; y++) {
      for (var x = 1; x < w - 1; x++) {
        int sum = 0;
        for (var dy = -1; dy <= 1; dy++) {
          final r = (y + dy) * w + x;
          sum += mask[r - 1] + mask[r] + mask[r + 1];
        }
        out[y * w + x] = sum >= 5 ? 1 : 0;
      }
    }
    return out;
  }

  static double _median3(double a, double b, double c) {
    if (a > b) {
      final t = a;
      a = b;
      b = t;
    }
    if (b > c) {
      final t = b;
      b = c;
      c = t;
    }
    return a > b ? a : b;
  }
}

/// İki Aşamalı "Önce Nesneyi Algıla & Kilitle -> Sonra Takip Et" Durum Makinesi.
///
/// - `searching`: Nesne aranır.
/// - `stabilizing`: Ardışık kararlı karelerde (`IoU >= 0.58`, `confidence >= 0.40`) nesne
///   doğrulanır ve kilitlenme yüzdesi `0..100%` dolar.
/// - `locked`: `LockedObjectModel` oluşturulur; sonraki karelerde renk ve konum kılavuzlu
///   takip yapılır, çok renkli nesnelerin yeni yüzleri yumuşak EMA ile modele eklenir.
/// - `trackingLost`: Nesne kadrajdan çıkarsa 3B füzyonu korumak için durum bildirilir;
///   nesne tekrar göründüğünde otomatik geri kilitlenir.
class ObjectDetectionTracker {
  /// Kilitlenmek için gereken ardışık kararlı kare sayısı.
  final int requiredStableFrames;

  ObjectDetectionState _state = ObjectDetectionState.searching;
  LockedObjectModel? _lockedModel;
  NormalizedRect? _lastCandidateBox;
  Vec2 _focusPoint = const Vec2(0.5, 0.52);
  int _stableCount = 0;
  int _lostFrames = 0;
  ObjectDetectionResult? _lastResult;

  ObjectDetectionTracker({this.requiredStableFrames = 4});

  ObjectDetectionState get state => _state;
  LockedObjectModel? get lockedModel => _lockedModel;
  Vec2 get focusPoint => _focusPoint;
  bool get isLocked => _state == ObjectDetectionState.locked;
  ObjectDetectionResult? get lastResult => _lastResult;

  /// Kullanıcı ekranda bir nesneye dokunduğunda odak noktasını o noktaya taşır ve yeniden kilitler.
  void setFocusPoint(double nx, double ny, {bool relock = true}) {
    _focusPoint = Vec2(nx.clamp(0.12, 0.88), ny.clamp(0.12, 0.88));
    if (relock) {
      _state = ObjectDetectionState.searching;
      _lockedModel = null;
      _lastCandidateBox = null;
      _stableCount = 0;
      _lostFrames = 0;
    }
  }

  /// Nesne kilidini ve takip durumunu sıfırlar (odak merkeze döner).
  void reset() {
    _state = ObjectDetectionState.searching;
    _lockedModel = null;
    _lastCandidateBox = null;
    _focusPoint = const Vec2(0.5, 0.52);
    _stableCount = 0;
    _lostFrames = 0;
    _lastResult = null;
  }

  /// Mevcut karedeki en iyi adayı anında kilitlemek için (kullanıcı manuel onay verirse).
  bool forceLockFromCurrentFrame(LiveRgbFrame frame) {
    final seg = ObjectSegmentationEngine.segmentFrame(
      frame,
      focusPoint: _focusPoint,
    );
    if (!seg.silhouette.hasObject || seg.boundingBox == null) {
      return false;
    }
    _lockedModel = LockedObjectModel(
      fgLabCenters: seg.fgLabCenters,
      fgClusterCount: seg.fgClusterCount,
      bgLabCenters: seg.bgLabCenters,
      bgClusterCount: seg.bgClusterCount,
      boundingBox: seg.boundingBox!,
      centroid: seg.centroid,
      dominantColorArgb: seg.dominantColorArgb,
      bgNoiseFloor: seg.bgNoiseFloor,
    );
    _state = ObjectDetectionState.locked;
    _stableCount = requiredStableFrames;
    _lostFrames = 0;
    return true;
  }

  /// Yeni kamera karesini işler; algılama, kilitlenme ve takip durumunu günceller.
  ObjectDetectionResult update(LiveRgbFrame frame) {
    final seg = ObjectSegmentationEngine.segmentFrame(
      frame,
      focusPoint: _focusPoint,
      lockedModel: _lockedModel,
    );

    final hasObj = seg.silhouette.hasObject && seg.boundingBox != null;
    final conf = seg.confidence;

    if (_lockedModel == null) {
      // AŞAMA 1: Önce nesneyi güvenle algıla ve kilitle
      if (hasObj && conf >= 0.36) {
        final box = seg.boundingBox!;
        final consistent =
            _lastCandidateBox == null || box.iou(_lastCandidateBox!) >= 0.52;
        if (consistent) {
          _stableCount++;
        } else {
          _stableCount = 1;
        }
        _lastCandidateBox = box;

        if (_stableCount >= requiredStableFrames) {
          _lockedModel = LockedObjectModel(
            fgLabCenters: seg.fgLabCenters,
            fgClusterCount: seg.fgClusterCount,
            bgLabCenters: seg.bgLabCenters,
            bgClusterCount: seg.bgClusterCount,
            boundingBox: box,
            centroid: seg.centroid,
            dominantColorArgb: seg.dominantColorArgb,
            bgNoiseFloor: seg.bgNoiseFloor,
          );
          _state = ObjectDetectionState.locked;
          _lostFrames = 0;
        } else {
          _state = ObjectDetectionState.stabilizing;
        }
      } else {
        _stableCount = math.max(0, _stableCount - 1);
        if (_stableCount == 0) {
          _lastCandidateBox = null;
          _state = ObjectDetectionState.searching;
        }
      }
    } else {
      // AŞAMA 2: Kilitli nesneyi kareler arasında kararlı biçimde takip et
      if (hasObj && conf >= 0.30) {
        final box = seg.boundingBox!;
        final prev = _lockedModel!;
        _lostFrames = 0;
        _state = ObjectDetectionState.locked;

        // Yumuşak EMA ile konum ve renk modelini yeni açılara uyarla
        const posAlpha = 0.35;
        final nextCentroid = Vec2(
          prev.centroid.x * (1.0 - posAlpha) + seg.centroid.x * posAlpha,
          prev.centroid.y * (1.0 - posAlpha) + seg.centroid.y * posAlpha,
        );
        final nextBox = NormalizedRect(
          left: prev.boundingBox.left * (1.0 - posAlpha) + box.left * posAlpha,
          top: prev.boundingBox.top * (1.0 - posAlpha) + box.top * posAlpha,
          right: prev.boundingBox.right * (1.0 - posAlpha) + box.right * posAlpha,
          bottom:
              prev.boundingBox.bottom * (1.0 - posAlpha) + box.bottom * posAlpha,
        );

        final updatedFg = _blendClusters(
          prev.fgLabCenters,
          prev.fgClusterCount,
          seg.fgLabCenters,
          seg.fgClusterCount,
          0.12,
        );

        _lockedModel = LockedObjectModel(
          fgLabCenters: updatedFg.centers,
          fgClusterCount: updatedFg.count,
          bgLabCenters: seg.bgClusterCount > 0 ? seg.bgLabCenters : prev.bgLabCenters,
          bgClusterCount:
              seg.bgClusterCount > 0 ? seg.bgClusterCount : prev.bgClusterCount,
          boundingBox: nextBox,
          centroid: nextCentroid,
          dominantColorArgb: seg.dominantColorArgb,
          bgNoiseFloor: prev.bgNoiseFloor * 0.8 + seg.bgNoiseFloor * 0.2,
        );
      } else {
        _lostFrames++;
        if (_lostFrames >= 2) {
          _state = ObjectDetectionState.trackingLost;
        }
      }
    }

    final lockProgress = _lockedModel != null
        ? 1.0
        : (_stableCount / math.max(1, requiredStableFrames)).clamp(0.0, 1.0);

    final (hintTr, hintEn) = switch (_state) {
      ObjectDetectionState.searching => (
          'Nesneyi çerçeveye alın veya üzerine dokunun',
          'Frame the object or tap directly on it',
        ),
      ObjectDetectionState.stabilizing => (
          'Nesne algılanıyor (%${(lockProgress * 100).round()}) — kamerayı sabit tutun',
          'Detecting object (${(lockProgress * 100).round()}%) — hold steady',
        ),
      ObjectDetectionState.locked => (
          'Nesne kilitlendi (%${(conf * 100).round()}) — taramaya hazır',
          'Object locked (${(conf * 100).round()}%) — ready to scan',
        ),
      ObjectDetectionState.trackingLost => (
          'Nesne kadrajdan çıktı — nesneyi tekrar ortalayın',
          'Object lost — center the object again',
        ),
    };

    final res = ObjectDetectionResult(
      silhouette: seg.silhouette,
      state: _state,
      confidence: conf,
      lockProgress: lockProgress,
      boundingBox: seg.boundingBox,
      centroid: seg.centroid,
      dominantColorArgb: seg.dominantColorArgb,
      statusHintTr: hintTr,
      statusHintEn: hintEn,
      mask: seg.mask,
      maskWidth: frame.width,
      maskHeight: frame.height,
    );
    _lastResult = res;
    return res;
  }

  static ({Float64List centers, int count}) _blendClusters(
    Float64List prev,
    int prevK,
    Float64List curr,
    int currK,
    double alpha,
  ) {
    if (prevK <= 0) return (centers: curr, count: currK);
    if (currK <= 0) return (centers: prev, count: prevK);

    final out = Float64List.fromList(prev);
    // Her mevcut kümeyi en yakın eski kümeye yumuşak harmanla
    for (var ci = 0; ci < currK; ci++) {
      final co = ci * 3;
      int bestPi = 0;
      double bestD = double.infinity;
      for (var pi = 0; pi < prevK; pi++) {
        final po = pi * 3;
        final d = ObjectSegmentationEngine.labDist(
          curr[co],
          curr[co + 1],
          curr[co + 2],
          prev[po],
          prev[po + 1],
          prev[po + 2],
        );
        if (d < bestD) {
          bestD = d;
          bestPi = pi;
        }
      }
      if (bestD < 32.0) {
        final po = bestPi * 3;
        out[po] = prev[po] * (1.0 - alpha) + curr[co] * alpha;
        out[po + 1] = prev[po + 1] * (1.0 - alpha) + curr[co + 1] * alpha;
        out[po + 2] = prev[po + 2] * (1.0 - alpha) + curr[co + 2] * alpha;
      }
    }
    return (centers: out, count: prevK);
  }
}
