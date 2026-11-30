import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers/giving_details_providers.dart';
import '../../../core/providers/user_role_provider.dart';
import '../../../core/theme/app_theme.dart';
import '../screens/how_to_give_screen.dart';

/// The way in to [HowToGiveScreen], on Home and on My Giving.
///
/// Members see it once there is an account to show; the Admin also sees it
/// before then, to add one.
class HowToGiveCard extends ConsumerWidget {
  const HowToGiveCard({super.key, this.topSpace = 0});

  /// Room above the card, taken only when the card is shown.
  final double topSpace;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final details = ref.watch(givingDetailsProvider);
    // Nothing is shown until the database has answered, or if it cannot.
    if (!details.hasValue || details.hasError) return const SizedBox.shrink();
    final isAdmin =
        ref.watch(userRoleProvider).valueOrNull?.isAdmin ?? false;
    final added = details.value != null;
    if (!added && !isAdmin) return const SizedBox.shrink();
    return Padding(
      padding: EdgeInsets.only(top: topSpace),
      child: Card(
        key: const Key('how-to-give'),
        child: ListTile(
          leading: const Icon(Icons.account_balance_outlined,
              color: AppColors.primary),
          title: Text(added
              ? 'How to give: tithe, offering and pledges'
              : "Add the church's giving account"),
          subtitle: Text(added
              ? "See the church's bank account and your reference"
              : 'Members will see where to send tithes, offerings and pledges'),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => Navigator.push(context,
              MaterialPageRoute(builder: (_) => const HowToGiveScreen())),
        ),
      ),
    );
  }
}
