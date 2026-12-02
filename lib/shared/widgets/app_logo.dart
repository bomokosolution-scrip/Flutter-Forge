import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import '../../core/constants/app_constants.dart';

class AppLogo extends StatelessWidget {
  const AppLogo({super.key, this.size = 64, this.hero = false});
  final double size;
  final bool hero;

  @override
  Widget build(BuildContext context) {
    final logo = SvgPicture.asset(AppAssets.logo, width: size, height: size);
    return hero ? Hero(tag: 'logo', child: logo) : logo;
  }
}
