import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers/profile_providers.dart';
import '../../../core/theme/app_theme.dart';
import '../screens/profile_screen.dart';

/// On Home, for a leader who has not given a phone number: a gentle ask, which
/// disappears once the number is saved.
class AddPhoneBanner extends ConsumerWidget {
  const AddPhoneBanner({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!ref.watch(leaderNeedsPhoneProvider)) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 16),
      child: InkWell(
        key: const Key('add-phone-banner'),
        borderRadius: BorderRadius.circular(12),
        onTap: () => Navigator.push(
            context, MaterialPageRoute(builder: (_) => const ProfileScreen())),
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: const Color(0xFFFFF8E1),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: AppColors.secondaryDark),
          ),
          child: const Row(
            children: [
              Icon(Icons.phone_outlined, color: AppColors.secondaryDark),
              SizedBox(width: 12),
              Expanded(
                child: Text(
                    'Add your phone number so members and other leaders can reach you. '
                    'Tap to open My profile.'),
              ),
              Icon(Icons.chevron_right),
            ],
          ),
        ),
      ),
    );
  }
}
