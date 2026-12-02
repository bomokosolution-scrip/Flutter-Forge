import 'package:flutter/material.dart';
import 'package:lottie/lottie.dart';

class LottieView extends StatelessWidget {
  const LottieView(this.asset, {super.key, this.size = 140, this.repeat = true});
  final String asset;
  final double size;
  final bool repeat;

  @override
  Widget build(BuildContext context) => RepaintBoundary(
        child: Lottie.asset(asset,
            width: size,
            height: size,
            repeat: repeat,
            errorBuilder: (_, __, ___) => SizedBox(
                width: size,
                height: size,
                child: const Center(child: CircularProgressIndicator()))),
      );
}
