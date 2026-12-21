import 'package:intl/intl.dart';

class AppFormatters {
  static final NumberFormat _inrFormat = NumberFormat.currency(
    locale: 'en_IN',
    symbol: '₹',
    decimalDigits: 2,
  );

  static String money(dynamic value) {
    final numVal = value is num ? value.toDouble() : double.tryParse('$value') ?? 0.0;
    return _inrFormat.format(numVal);
  }

  static double toDouble(dynamic value) {
    if (value is num) return value.toDouble();
    return double.tryParse('$value') ?? 0.0;
  }

  static String shortDate(String? iso) {
    if (iso == null || iso.isEmpty) return '—';
    final dt = DateTime.tryParse(iso)?.toLocal();
    if (dt == null) return iso;
    return DateFormat('dd MMM yyyy').format(dt);
  }

  static String dateTimeLabel(String? iso) {
    if (iso == null || iso.isEmpty) return '—';
    final dt = DateTime.tryParse(iso)?.toLocal();
    if (dt == null) return iso;
    return DateFormat('dd MMM yyyy, hh:mm a').format(dt);
  }

  static String ymd(DateTime dt) => DateFormat('yyyy-MM-dd').format(dt);
  static String ym(DateTime dt) => DateFormat('yyyy-MM').format(dt);
}

class GreetingWish {
  final String title;
  final String emoji;
  final String subtitle;
  const GreetingWish(this.title, this.emoji, this.subtitle);

  static GreetingWish now() {
    final hour = DateTime.now().hour;
    if (hour >= 5 && hour < 12) {
      return const GreetingWish(
        'Good morning',
        '🌅',
        'Wishing you and your family a bright and prosperous day.',
      );
    }
    if (hour >= 12 && hour < 17) {
      return const GreetingWish(
        'Good afternoon',
        '☀️',
        'Hope your day is productive. Here is your midday family financial snapshot.',
      );
    }
    if (hour >= 17 && hour < 21) {
      return const GreetingWish(
        'Good evening',
        '🌇',
        'Review today’s financial movements and family transactions.',
      );
    }
    return const GreetingWish(
      'Good night',
      '🌙',
      'All accounts are balanced and secured. Sleep well!',
    );
  }
}

const List<String> financialTips = [
  'Tracking small daily expenses saves up to 15% monthly on family spending!',
  'Internal fund transfers between accounts do not count as expenses — keeping your analytics accurate.',
  'Admin can add family members with their email so they can sign in and track individual balances.',
  'Assigning accounts to specific family members gives transparent individual and combined balances.',
  'Setting monthly category budgets alerts you before overspending happens.',
  'Repayments on family loans automatically credit the chosen account and family member.',
];
