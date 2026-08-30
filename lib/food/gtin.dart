// lib/food/gtin.dart
//
// COMMERCIAL PRODUCT IDENTITY
// ===========================
//
// A GTIN identifies a *product on a shelf*. It is not a Taco Tuesday food id
// (see FoodId): several USDA records can carry the same GTIN as manufacturers
// resubmit labels, and generic foods have none at all.
//
// Storage rules:
//   * TEXT, never an integer. Integer storage destroys leading zeros, and
//     "0049000050103" and "49000050103" must not become different products.
//   * Normalised to GTIN-14 by zero-padding, so a UPC-A (12 digits) and its
//     EAN-13 form compare equal — they are the same product.
//   * Implausibly short codes are rejected, not padded. Padding "12345" to
//     14 digits invents a product identity that does not exist.

/// Normalisation and validation for barcodes.
class Gtin {
  const Gtin._();

  /// Canonical stored width.
  static const int canonicalLength = 14;

  /// Shortest input accepted. GTIN-8 is the smallest real GTIN format, so
  /// anything below it is a typo or a partial scan, not a product code.
  static const int minimumLength = 8;

  /// Normalises [raw] to a GTIN-14 string, or returns null if it is not a
  /// plausible barcode.
  ///
  /// Accepts the real-world spellings: UPC-A (12), EAN-13 (13), GTIN-14, GTIN-8,
  /// and any of those with separators. Never throws — values arrive from
  /// third-party data and from scanners.
  static String? normalize(String? raw) {
    if (raw == null) return null;

    final digits = _digitsOf(raw);
    if (digits.length < minimumLength) return null;
    if (digits.length > canonicalLength) return null;

    // All-zero is a placeholder some suppliers submit; it identifies nothing.
    if (int.tryParse(digits) == 0) return null;

    return digits.padLeft(canonicalLength, '0');
  }

  /// Whether [raw] normalises to a usable GTIN.
  static bool isValid(String? raw) => normalize(raw) != null;

  /// Whether two barcodes denote the same product, comparing canonically.
  ///
  /// A UPC-A and its EAN-13 form are the same product and must compare equal.
  static bool sameProduct(String? a, String? b) {
    final left = normalize(a);
    final right = normalize(b);
    return left != null && right != null && left == right;
  }

  /// Verifies the GS1 mod-10 check digit.
  ///
  /// Deliberately NOT applied by [normalize]: USDA branded data contains
  /// records whose check digit does not validate, and dropping those foods
  /// would lose real products. Exposed so the Phase 5 curation pipeline can
  /// use it as a *quality signal* when choosing between competing records.
  static bool hasValidCheckDigit(String? raw) {
    final digits = normalize(raw);
    if (digits == null) return false;

    var sum = 0;
    // Weights alternate 3,1,3,1... reading right to left from the digit
    // immediately before the check digit.
    for (var i = 0; i < canonicalLength - 1; i++) {
      final digit = digits.codeUnitAt(i) - 0x30;
      final positionFromRight = canonicalLength - 1 - i;
      sum += digit * (positionFromRight.isOdd ? 3 : 1);
    }
    final expected = (10 - (sum % 10)) % 10;
    return expected == digits.codeUnitAt(canonicalLength - 1) - 0x30;
  }

  static String _digitsOf(String raw) {
    final buffer = StringBuffer();
    for (var i = 0; i < raw.length; i++) {
      final code = raw.codeUnitAt(i);
      if (code >= 0x30 && code <= 0x39) {
        buffer.writeCharCode(code);
      } else if (code == 0x20 || code == 0x2D) {
        continue; // space or hyphen — common formatting
      } else {
        return ''; // any other character means this is not a barcode
      }
    }
    return buffer.toString();
  }
}
