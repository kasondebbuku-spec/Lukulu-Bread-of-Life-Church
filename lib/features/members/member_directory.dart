import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/providers/user_role_provider.dart';
import '../../models/member.dart';
import '../../models/ministry_position.dart';
import '../../models/phone_login.dart';
import '../../repositories/repository_providers.dart';
import 'screens/account_roles_screen.dart';

/// One person in the Members Directory. Everyone in it is a member, leaders
/// included. They come from their app account, from being typed in by someone,
/// or both.
class DirectoryEntry {
  const DirectoryEntry({
    this.account,
    this.typed = const [],
    this.mayAlreadyUseApp = false,
  });

  /// Their app account, if they registered.
  final RegisteredAccount? account;

  /// The entries typed into the directory for this same person.
  final List<Member> typed;

  /// A typed entry whose name matches an app account, with nothing else to show
  /// they are the same person.
  final bool mayAlreadyUseApp;

  bool get usesApp => account != null;

  String get name => account?.name ?? typed.first.name;

  /// Church roles and ministry positions an Admin has approved. Being the app's
  /// Admin is not a place of leadership in the church, so it is not listed.
  List<String> get leadership => [
        for (final r in UserRole.values)
          if (r != UserRole.member &&
              r != UserRole.admin &&
              (account?.access.roles.contains(r) ?? false))
            r.label,
        for (final p in account?.access.positions.values ??
            const <MinistryPosition>[])
          p.label,
      ];

  bool get isLeader => leadership.isNotEmpty;

  /// Their email addresses, each once.
  List<String> get emails {
    final seen = <String, String>{};
    for (final e in [account?.email ?? '', for (final m in typed) m.email]) {
      // A phone account carries its login number here instead of an email.
      if (e.contains('@')) seen.putIfAbsent(e.trim().toLowerCase(), e.trim);
    }
    return seen.values.toList();
  }

  /// Their phone numbers, each once, the number they gave the app first.
  List<String> get phones {
    final login = account?.email ?? '';
    final seen = <String, String>{};
    for (final raw in [
      account?.contactPhone ?? '',
      if (!login.contains('@')) login,
      for (final m in typed) m.phone,
    ]) {
      if (raw.trim().isEmpty) continue;
      final digits = _digits(raw);
      seen.putIfAbsent(digits ?? raw.trim(),
          () => digits == null ? raw.trim() : prettyPhone(digits));
    }
    return seen.values.toList();
  }

  bool matches(String search) {
    final words = search.trim().toLowerCase();
    if (words.isEmpty) return true;
    final numbers = words.replaceAll(RegExp(r'[^0-9]'), '');
    return [name, ...emails, ...leadership]
            .any((t) => t.toLowerCase().contains(words)) ||
        (numbers.length >= 3 &&
            !words.contains(RegExp(r'[a-z@]')) &&
            phones.any((p) => p.replaceAll(RegExp(r'[^0-9]'), '').contains(
                numbers.startsWith('0') ? numbers.substring(1) : numbers)));
  }
}

/// A number in one form, however it was written; null if it is not a number.
/// Numbers saved by the app are digits with the country code.
String? _digits(String phone) => normalizePhone(phone);

/// A name with its words in a fixed order, so `Banda  Ruth` is `Ruth Banda`.
String _nameKey(String name) => (name
        .trim()
        .toLowerCase()
        .split(RegExp(r'\s+'))
      ..sort())
    .join(' ');

/// Whether a typed entry is the person with this account. The name must match,
/// and so must an email or a phone number: families share phones, and nobody may
/// disappear into someone else's line.
bool _samePerson(Member m, RegisteredAccount a) {
  if (_nameKey(m.name) != _nameKey(a.name)) return false;
  final email = m.email.trim().toLowerCase();
  if (email.isNotEmpty && email == a.email.trim().toLowerCase()) return true;
  final phone = _digits(m.phone);
  if (phone == null) return false;
  return phone == _digits(a.contactPhone) ||
      (!a.email.contains('@') && phone == _digits(a.email));
}

/// Everyone, by name: each app account once, then whoever was only typed in.
List<DirectoryEntry> buildDirectory(
    List<Member> typed, List<RegisteredAccount> accounts) {
  final left = [...typed];
  final entries = <DirectoryEntry>[];
  for (final a in accounts) {
    final theirs = left.where((m) => _samePerson(m, a)).toList();
    left.removeWhere(theirs.contains);
    entries.add(DirectoryEntry(account: a, typed: theirs));
  }
  final appNames = {for (final a in accounts) _nameKey(a.name)};
  for (final m in left) {
    entries.add(DirectoryEntry(
        typed: [m], mayAlreadyUseApp: appNames.contains(_nameKey(m.name))));
  }
  entries.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
  return entries;
}

class MemberDirectory {
  const MemberDirectory(this.entries,
      {this.loadingAccounts = false, this.accountsFailed = false});

  final List<DirectoryEntry> entries;
  final bool loadingAccounts;

  /// Only the typed entries could be loaded.
  final bool accountsFailed;

  int get leaders => entries.where((e) => e.isLeader).length;
  int get notOnApp => entries.where((e) => !e.usesApp).length;
}

final memberDirectoryProvider =
    Provider.autoDispose<AsyncValue<MemberDirectory>>((ref) {
  final accounts = ref.watch(registeredAccountsProvider);
  return ref.watch(membersProvider).whenData((typed) => MemberDirectory(
        buildDirectory(typed, accounts.valueOrNull ?? const []),
        loadingAccounts: accounts.isLoading && !accounts.hasValue,
        accountsFailed: accounts.hasError,
      ));
});
