import 'package:flutter/material.dart' hide Text;
import 'package:flutterforge/shared/widgets/tr_text.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_svg/flutter_svg.dart';
import '../../core/constants/app_constants.dart';
import '../../core/constants/l10n.dart';
import '../../core/utils/launcher.dart';
import 'scale_tap.dart';

class ContactButton extends ConsumerWidget {
  const ContactButton({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) => ScaleTap(
        child: FilledButton.icon(
          onPressed: () => openWhatsApp(context),
          icon: SvgPicture.asset(AppAssets.whatsapp, width: 22, height: 22),
          label: Text(ref.watch(stringsProvider).get('contact')),
        ),
      );
}
