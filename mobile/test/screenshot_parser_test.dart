import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:family_finance_360_mobile/src/screens/screenshot_import_screen.dart';
import 'package:family_finance_360_mobile/src/services/api_client.dart';
import 'package:family_finance_360_mobile/src/services/platform_bridge.dart';
import 'package:family_finance_360_mobile/src/services/screenshot_parser.dart';
import 'package:family_finance_360_mobile/src/state/app_store.dart';

void main() {
  test('ScreenshotParser extracts all 6 PhonePe rows date-wise accurately', () {
    final scan = OcrScanResult(
      imageWidth: 1080,
      imageHeight: 2400,
      fullText: '',
      lines: [
        // Top phone bar & search chrome
        const OcrLine(text: '23:43', left: 40, top: 28, right: 140, bottom: 72),
        const OcrLine(text: 'History', left: 42, top: 150, right: 200, bottom: 200),
        const OcrLine(text: 'Search', left: 160, top: 260, right: 320, bottom: 300),

        // Row 1 (21 Dec 2026)
        const OcrLine(text: 'Paid to', left: 195, top: 530, right: 310, bottom: 565),
        const OcrLine(text: 'MAHIGUN NISA', left: 195, top: 572, right: 480, bottom: 615),
        const OcrLine(text: '₹40', left: 930, top: 565, right: 1020, bottom: 615),
        const OcrLine(text: '5 hours ago', left: 195, top: 645, right: 375, bottom: 680),
        const OcrLine(text: 'Debited from', left: 730, top: 645, right: 940, bottom: 680),

        // Row 2 (21 Dec 2026, Income)
        const OcrLine(text: 'Received from', left: 195, top: 750, right: 410, bottom: 785),
        const OcrLine(text: 'SUVHAM NAYAK', left: 195, top: 792, right: 500, bottom: 835),
        const OcrLine(text: '+ ₹15,000', left: 820, top: 785, right: 1020, bottom: 835),
        const OcrLine(text: '13 hours ago', left: 195, top: 865, right: 390, bottom: 900),
        const OcrLine(text: 'Credited to', left: 740, top: 865, right: 940, bottom: 900),

        // Row 3 (20 Dec 2026 - 1 day ago)
        const OcrLine(text: 'Paid to', left: 195, top: 970, right: 310, bottom: 1005),
        const OcrLine(text: 'Srtl Civil Supervisor Jha Jii Tp03', left: 195, top: 1012, right: 710, bottom: 1055),
        const OcrLine(text: '₹30', left: 930, top: 1005, right: 1020, bottom: 1055),
        const OcrLine(text: '1 day ago', left: 195, top: 1085, right: 360, bottom: 1120),
        const OcrLine(text: 'Debited from', left: 730, top: 1085, right: 940, bottom: 1120),

        // Row 4 (20 Dec 2026 - 1 day ago)
        const OcrLine(text: 'Paid to', left: 195, top: 1190, right: 310, bottom: 1225),
        const OcrLine(text: 'AMARJIT RAJAK', left: 195, top: 1232, right: 480, bottom: 1275),
        const OcrLine(text: '₹30', left: 930, top: 1225, right: 1020, bottom: 1275),
        const OcrLine(text: '1 day ago', left: 195, top: 1305, right: 360, bottom: 1340),
        const OcrLine(text: 'Debited from', left: 730, top: 1305, right: 940, bottom: 1340),

        // Row 5 (20 Dec 2026 - 1 day ago)
        const OcrLine(text: 'Paid to', left: 195, top: 1410, right: 310, bottom: 1445),
        const OcrLine(text: 'RADHESHYAM THAKUR', left: 195, top: 1452, right: 560, bottom: 1495),
        const OcrLine(text: '₹70', left: 930, top: 1445, right: 1020, bottom: 1495),
        const OcrLine(text: '1 day ago', left: 195, top: 1525, right: 360, bottom: 1560),
        const OcrLine(text: 'Debited from', left: 730, top: 1525, right: 940, bottom: 1560),

        // Row 6 (19 Dec 2026)
        const OcrLine(text: 'Paid to', left: 195, top: 1630, right: 310, bottom: 1665),
        const OcrLine(text: 'ROSHNI TIRKEY', left: 195, top: 1672, right: 480, bottom: 1715),
        const OcrLine(text: '₹10', left: 930, top: 1665, right: 1020, bottom: 1715),
        const OcrLine(text: '19 Dec', left: 195, top: 1745, right: 340, bottom: 1780),
        const OcrLine(text: 'Debited from', left: 730, top: 1745, right: 940, bottom: 1780),

        // Bottom nav noise
        const OcrLine(text: 'Home', left: 50, top: 2220, right: 150, bottom: 2270),
        const OcrLine(text: 'History', left: 900, top: 2220, right: 1020, bottom: 2270),
      ],
    );

    final parsed = ScreenshotParser.parseOcrResult(
      scan,
      referenceDate: DateTime(2026, 12, 21, 23, 45),
    );

    expect(parsed.items.length, 6);

    expect(parsed.items[0].description, 'Paid to MAHIGUN NISA');
    expect(parsed.items[0].amount, 40.0);
    expect(parsed.items[0].transactionType, 'expense');
    expect(parsed.items[0].dateKey, '2026-12-21');

    expect(parsed.items[1].description, 'Received from SUVHAM NAYAK');
    expect(parsed.items[1].amount, 15000.0);
    expect(parsed.items[1].transactionType, 'income');
    expect(parsed.items[1].dateKey, '2026-12-21');

    expect(parsed.items[2].description, 'Paid to Srtl Civil Supervisor Jha Jii Tp03');
    expect(parsed.items[2].amount, 30.0);
    expect(parsed.items[2].dateKey, '2026-12-20');

    expect(parsed.items[3].description, 'Paid to AMARJIT RAJAK');
    expect(parsed.items[3].amount, 30.0);
    expect(parsed.items[3].dateKey, '2026-12-20');

    expect(parsed.items[4].description, 'Paid to RADHESHYAM THAKUR');
    expect(parsed.items[4].amount, 70.0);
    expect(parsed.items[4].dateKey, '2026-12-20');

    expect(parsed.items[5].description, 'Paid to ROSHNI TIRKEY');
    expect(parsed.items[5].amount, 10.0);
    expect(parsed.items[5].dateKey, '2026-12-19');
  });

  testWidgets('ScreenshotImportScreen prompts user with Expense/Income chips date-wise', (tester) async {
    final store = AppStore(ApiClient());
    final scan = OcrScanResult(
      imageWidth: 1080,
      imageHeight: 2400,
      fullText: '',
      lines: const [
        OcrLine(text: '23:43', left: 40, top: 28, right: 140, bottom: 72),
        OcrLine(text: 'Paid to', left: 195, top: 530, right: 310, bottom: 565),
        OcrLine(text: 'MAHIGUN NISA', left: 195, top: 572, right: 480, bottom: 615),
        OcrLine(text: '₹40', left: 930, top: 565, right: 1020, bottom: 615),
        OcrLine(text: '5 hours ago', left: 195, top: 645, right: 375, bottom: 680),
        OcrLine(text: 'Debited from', left: 730, top: 645, right: 940, bottom: 680),
        OcrLine(text: 'Received from', left: 195, top: 750, right: 410, bottom: 785),
        OcrLine(text: 'SUVHAM NAYAK', left: 195, top: 792, right: 500, bottom: 835),
        OcrLine(text: '+ ₹15,000', left: 820, top: 785, right: 1020, bottom: 835),
        OcrLine(text: '13 hours ago', left: 195, top: 865, right: 390, bottom: 900),
        OcrLine(text: 'Credited to', left: 740, top: 865, right: 940, bottom: 900),
      ],
    );

    await tester.pumpWidget(
      MaterialApp(
        home: ScreenshotImportScreen(store: store, initialScan: scan),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Paid to MAHIGUN NISA'), findsWidgets);
    expect(find.text('Transaction Type:'), findsWidgets);
    expect(find.text('Save 2 Selected Transactions'), findsOneWidget);

    await tester.drag(find.byType(ListView), const Offset(0, -400));
    await tester.pumpAndSettle();
    expect(find.text('Received from SUVHAM NAYAK'), findsWidgets);
  });
}
