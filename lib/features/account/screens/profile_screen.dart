import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers/current_user_provider.dart';
import '../../../core/providers/firebase_providers.dart';
import '../../../core/providers/profile_picture_providers.dart';
import '../../../core/providers/profile_providers.dart';
import '../../../core/providers/user_profile_provider.dart';
import '../../../core/providers/user_role_provider.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/member_avatar.dart';
import '../../../core/widgets/role_badge.dart';
import '../../../models/phone_login.dart';
import '../../../services/profile_service.dart';
import '../../leaders/screens/leaders_screen.dart';
import 'change_password_screen.dart';

/// "My profile": see how you log in and what you serve as, and change your name
/// and contact phone number.
class ProfileScreen extends ConsumerStatefulWidget {
  const ProfileScreen({super.key});

  @override
  ConsumerState<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends ConsumerState<ProfileScreen> {
  final _formKey = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _phone = TextEditingController();
  bool _filled = false;
  bool _saving = false;
  String? _error;
  bool _photoBusy = false;
  String? _photoError;

  @override
  void dispose() {
    _name.dispose();
    _phone.dispose();
    super.dispose();
  }

  /// Puts the saved details into the boxes once, when they have loaded. Later
  /// updates must not overwrite what is being typed.
  void _fill(Map<String, dynamic> data) {
    if (_filled) return;
    _filled = true;
    _name.text = data['name'] as String? ?? '';
    final phone = data['phone'] as String? ?? '';
    _phone.text = phone.isEmpty ? '' : prettyPhone(phone);
  }

  Future<void> _save() async {
    if (_saving || !_formKey.currentState!.validate()) return;
    final uid = ref.read(currentUserIdProvider);
    if (uid == null) return;
    final messenger = ScaffoldMessenger.of(context);
    final typed = _phone.text.trim();
    final phone = typed.isEmpty ? null : normalizePhone(typed);
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await ref
          .read(profileServiceProvider)
          .save(uid: uid, name: _name.text.trim(), phone: phone);
      if (mounted && phone != null) _phone.text = prettyPhone(phone);
      messenger.showSnackBar(const SnackBar(content: Text('Your details are saved.')));
    } catch (_) {
      if (mounted) {
        setState(() => _error =
            'Could not save your details. Nothing was changed. Please try again.');
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  /// Chooses a photo (cut square and shrunk in the browser) and saves it.
  Future<void> _choosePhoto() async {
    final uid = ref.read(currentUserIdProvider);
    if (uid == null || _photoBusy) return;
    setState(() {
      _photoBusy = true;
      _photoError = null;
    });
    try {
      final jpeg = await ref.read(profilePicturePickerProvider)();
      if (jpeg == null) return; // cancelled
      await ref.read(profilePictureRepositoryProvider).save(uid, jpeg);
      ref.invalidate(profilePictureProvider(uid));
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('Your photo is saved.')));
      }
    } catch (e) {
      if (mounted) {
        setState(() => _photoError = e is StateError
            ? e.message
            : 'Could not save your photo. Check your connection and try again.');
      }
    } finally {
      if (mounted) setState(() => _photoBusy = false);
    }
  }

  Future<void> _removePhoto() async {
    final uid = ref.read(currentUserIdProvider);
    if (uid == null || _photoBusy) return;
    setState(() {
      _photoBusy = true;
      _photoError = null;
    });
    try {
      await ref.read(profilePictureRepositoryProvider).remove(uid);
      ref.invalidate(profilePictureProvider(uid));
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('Your photo is removed.')));
      }
    } catch (_) {
      if (mounted) {
        setState(() => _photoError =
            'Could not remove your photo. Check your connection and try again.');
      }
    } finally {
      if (mounted) setState(() => _photoBusy = false);
    }
  }

  /// The photo, with buttons to add, change or remove it, and who can see it.
  Widget _photoSection(String name) {
    final uid = ref.watch(currentUserIdProvider);
    final has = uid != null &&
        ref.watch(profilePictureProvider(uid)).valueOrNull != null;
    return Column(
      key: const Key('photo-section'),
      children: [
        MemberAvatar(
            uid: uid ?? '',
            name: name,
            radius: 52,
            backgroundColor: AppColors.primary),
        const SizedBox(height: 10),
        Wrap(
          alignment: WrapAlignment.center,
          spacing: 8,
          children: [
            OutlinedButton.icon(
              key: const Key('choose-photo'),
              onPressed: _photoBusy ? null : _choosePhoto,
              icon: const Icon(Icons.photo_camera_outlined),
              label: Text(_photoBusy
                  ? 'Saving...'
                  : has
                      ? 'Change photo'
                      : 'Add a photo'),
            ),
            if (has)
              TextButton(
                key: const Key('remove-photo'),
                onPressed: _photoBusy ? null : _removePhoto,
                child: const Text('Remove photo'),
              ),
          ],
        ),
        if (_photoError != null)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(_photoError!,
                key: const Key('photo-error'),
                style: TextStyle(color: Theme.of(context).colorScheme.error)),
          ),
        const SizedBox(height: 6),
        const Text(
            'Your photo helps the church know who is who. Only you and the people who keep the Members Directory (Admin, Secretariat, Hospitality and the Pastor) can see it. You can remove it at any time.',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 12, color: AppColors.textSecondary)),
        const SizedBox(height: 18),
      ],
    );
  }

  void _open(Widget screen) =>
      Navigator.push(context, MaterialPageRoute(builder: (_) => screen));

  @override
  Widget build(BuildContext context) {
    final profile = ref.watch(userProfileProvider);
    final access = ref.watch(userRoleProvider).valueOrNull ?? UserAccess.member;
    final email = ref.watch(authStateChangesProvider).valueOrNull?.email;
    final loginPhone = phoneFromLoginEmail(email);
    final theme = Theme.of(context);
    final data = profile.valueOrNull;
    if (data != null) _fill(data);

    return Scaffold(
      appBar: AppBar(title: const Text('My profile')),
      body: data == null
          ? Center(
              child: profile.hasError
                  ? const Text('Your profile could not be loaded.')
                  : const CircularProgressIndicator())
          : Form(
              key: _formKey,
              child: ListView(
                padding: const EdgeInsets.all(20),
                children: [
                  Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 520),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          _photoSection(_name.text.isEmpty
                              ? (data['name'] as String? ?? '')
                              : _name.text),
                          if (loginPhone != null)
                            Text('You log in with ${prettyPhone(loginPhone)}',
                                key: const Key('login-line'))
                          else if (email != null)
                            Text('You log in with $email',
                                key: const Key('login-line')),
                          const SizedBox(height: 8),
                          Align(
                              alignment: Alignment.centerLeft,
                              child: RoleBadge(role: access)),
                          for (final p in access.positions.values)
                            Padding(
                              padding: const EdgeInsets.only(top: 4),
                              child: Text(p.label),
                            ),
                          const SizedBox(height: 18),
                          TextFormField(
                            key: const Key('profile-name'),
                            controller: _name,
                            maxLength: profileNameMaxLength,
                            textCapitalization: TextCapitalization.words,
                            decoration: const InputDecoration(
                                labelText: 'Full name',
                                prefixIcon: Icon(Icons.person_outline)),
                            validator: (v) => (v ?? '').trim().isEmpty
                                ? 'Enter your name'
                                : null,
                          ),
                          const SizedBox(height: 8),
                          TextFormField(
                            key: const Key('profile-phone'),
                            controller: _phone,
                            keyboardType: TextInputType.phone,
                            decoration: const InputDecoration(
                                labelText: 'Contact phone number',
                                hintText: 'e.g. 097 123 4567',
                                errorMaxLines: 3,
                                prefixIcon: Icon(Icons.phone_outlined)),
                            validator: (v) {
                              final t = (v ?? '').trim();
                              if (t.isEmpty || normalizePhone(t) != null) {
                                return null;
                              }
                              return phoneProblem(t);
                            },
                          ),
                          const SizedBox(height: 6),
                          Text(
                              access.isLeaderAccount
                                  ? 'Church members and other leaders can see this number in '
                                      'the Leaders directory, so they can call or message you on '
                                      'WhatsApp. Clear it here if you would rather not share it.'
                                  : 'Ordinary members cannot see this number.',
                              style: theme.textTheme.bodySmall),
                          if (loginPhone != null) ...[
                            const SizedBox(height: 4),
                            Text(
                                'Changing it does not change the number you log in '
                                'with.',
                                key: const Key('login-number-note'),
                                style: theme.textTheme.bodySmall?.copyWith(
                                    color: AppColors.goldInk,
                                    fontWeight: FontWeight.w700)),
                          ],
                          if (_error != null)
                            Padding(
                              padding: const EdgeInsets.only(top: 10),
                              child: Text(_error!,
                                  key: const Key('profile-error'),
                                  style: TextStyle(
                                      color: theme.colorScheme.error)),
                            ),
                          const SizedBox(height: 16),
                          FilledButton.icon(
                            key: const Key('save-profile'),
                            onPressed: _saving ? null : _save,
                            icon: const Icon(Icons.save_outlined),
                            label: Text(_saving ? 'Saving...' : 'Save my details'),
                          ),
                          const Divider(height: 36),
                          ListTile(
                            contentPadding: EdgeInsets.zero,
                            leading: const Icon(Icons.lock_outline),
                            title: const Text('Change password'),
                            trailing: const Icon(Icons.chevron_right),
                            onTap: () => _open(const ChangePasswordScreen()),
                          ),
                          ListTile(
                            contentPadding: EdgeInsets.zero,
                            leading: const Icon(Icons.groups_outlined),
                            title: const Text('Ask for a role or ministry position'),
                            subtitle: const Text('In the Leaders directory'),
                            trailing: const Icon(Icons.chevron_right),
                            onTap: () => _open(const LeadersScreen()),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
    );
  }
}
