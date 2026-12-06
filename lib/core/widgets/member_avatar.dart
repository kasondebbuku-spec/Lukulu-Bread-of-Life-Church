import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../providers/firebase_providers.dart';
import '../providers/profile_picture_providers.dart';
import '../theme/app_theme.dart';

/// A person's round photo, or their first letter (or [fallback]) when they have
/// none or this account may not see it. With no [uid] it is the signed-in
/// person's own.
class MemberAvatar extends ConsumerWidget {
  const MemberAvatar({
    super.key,
    this.uid,
    required this.name,
    this.radius = 20,
    this.fallback,
    this.backgroundColor,
    this.enlargeOnTap = false,
  });

  final String? uid;
  final String name;
  final double radius;

  /// What shows without a photo, instead of the first letter.
  final Widget? fallback;
  final Color? backgroundColor;

  /// Tapping a photo shows it large (for telling who someone is).
  final bool enlargeOnTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Read the signed-in person without ever throwing, so a photo can never
    // break the screen it sits on.
    final who = uid ?? ref.watch(authStateChangesProvider).valueOrNull?.uid ?? '';
    final photo =
        who.isEmpty ? null : ref.watch(profilePictureProvider(who)).valueOrNull;
    final avatar = CircleAvatar(
      key: Key(photo == null ? 'avatar-initial' : 'avatar-photo'),
      radius: radius,
      backgroundColor: backgroundColor,
      backgroundImage: photo == null ? null : MemoryImage(photo),
      child: photo != null
          ? null
          : fallback ??
              Text(name.trim().isEmpty ? '?' : name.trim()[0].toUpperCase(),
                  style: TextStyle(
                      fontWeight: FontWeight.w700,
                      color: backgroundColor == null
                          ? null
                          : AppColors.secondaryLight)),
    );
    if (!enlargeOnTap || photo == null) return avatar;
    return GestureDetector(
      onTap: () => showDialog<void>(
        context: context,
        builder: (context) => Dialog(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                ClipRRect(
                    borderRadius: BorderRadius.circular(12),
                    child: Image.memory(photo, width: 320, height: 320, fit: BoxFit.cover)),
                const SizedBox(height: 8),
                Text(name, style: Theme.of(context).textTheme.titleMedium),
                TextButton(
                    onPressed: () => Navigator.pop(context),
                    child: const Text('Close')),
              ],
            ),
          ),
        ),
      ),
      child: avatar,
    );
  }
}
