import 'package:flutter/material.dart';
import 'package:shimmer/shimmer.dart';

/// Skeleton loader affiché pendant les appels API.
class SkeletonList extends StatelessWidget {
  const SkeletonList({super.key, this.count = 3, this.height = 68});
  final int count;
  final double height;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Shimmer.fromColors(
      baseColor: dark ? const Color(0xFF1E293B) : const Color(0xFFE2E8F0),
      highlightColor: dark ? const Color(0xFF334155) : const Color(0xFFF1F5F9),
      child: Column(
        children: List.generate(
            count,
            (_) => Container(
                  height: height,
                  margin: const EdgeInsets.only(bottom: 12),
                  decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(18)),
                )),
      ),
    );
  }
}
