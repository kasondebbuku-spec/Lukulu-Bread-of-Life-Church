import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers/current_user_provider.dart';
import '../../../core/providers/sign_request_providers.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/date_format.dart';
import '../../../models/sunday_income_form.dart';
import '../screens/income_form_detail_screen.dart';

/// On Home: a Sunday Income Form waiting for the signed-in person's signature,
/// because Finance linked them to a line. Gone once they have signed.
class SignRequestBanner extends ConsumerWidget {
  const SignRequestBanner({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final forms = ref.watch(formsToSignProvider);
    if (forms.isEmpty) return const SizedBox.shrink();
    final uid = ref.watch(currentUserIdProvider) ?? '';
    final first = forms.first;
    final lines = first.waitingOn(uid).map((r) => r.label).join(' and ');
    return Padding(
      padding: const EdgeInsets.only(top: 16),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () => Navigator.push(
            context,
            MaterialPageRoute(
                builder: (_) => IncomeFormDetailScreen(form: first))),
        child: Container(
          key: const Key('sign-request'),
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: const Color(0xFFF3E5F5),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: AppColors.primary),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Icon(Icons.draw_outlined, color: AppColors.primary),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Sunday income form to sign',
                        style: Theme.of(context)
                            .textTheme
                            .titleMedium
                            ?.copyWith(fontWeight: FontWeight.w700)),
                    const SizedBox(height: 4),
                    Text('${formatDate(first.date)} · ${first.service.label} '
                        'service: check the figures and sign as $lines.'),
                    if (forms.length > 1)
                      Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Text('and ${forms.length - 1} more form'
                            '${forms.length - 1 == 1 ? '' : 's'} to sign'),
                      ),
                  ],
                ),
              ),
              const Icon(Icons.chevron_right),
            ],
          ),
        ),
      ),
    );
  }
}
