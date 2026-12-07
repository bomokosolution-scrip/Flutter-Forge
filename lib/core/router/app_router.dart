import 'dart:typed_data';
import 'package:animations/animations.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import '../../features/about/about_page.dart';
import '../../features/ai/ai_page.dart';
import '../../features/inbox/inbox_page.dart';
import '../../features/ai/assistant_page.dart';
import '../../features/billing/premium_page.dart';
import '../../features/home/home_page.dart';
import '../../features/import/import_page.dart';
import '../../features/onboarding/onboarding_page.dart';
import '../../features/projects/project_detail_page.dart';
import '../../features/projects/projects_page.dart';
import '../../features/settings/settings_page.dart';
import '../../features/shell/shell_page.dart';
import '../../features/splash/splash_page.dart';
import '../../shared/models/repo.dart';

/// Transition FadeThrough (package animations) pour toutes les pages.
CustomTransitionPage<void> _page(GoRouterState s, Widget child) => CustomTransitionPage<void>(
      key: s.pageKey,
      child: child,
      transitionDuration: const Duration(milliseconds: 350),
      transitionsBuilder: (context, anim, secondary, child) =>
          FadeThroughTransition(animation: anim, secondaryAnimation: secondary, child: child),
    );

/// Onglets du menu du bas : changement instantané (pas de fondu, donc pas de scintillement).
NoTransitionPage<void> _tab(GoRouterState s, Widget child) => NoTransitionPage<void>(key: s.pageKey, child: child);

final appRouter = GoRouter(
  initialLocation: '/',
  routes: [
    GoRoute(path: '/', pageBuilder: (c, s) => _page(s, const SplashPage())),
    GoRoute(path: '/onboarding', pageBuilder: (c, s) => _page(s, const OnboardingPage())),
    ShellRoute(
      builder: (c, s, child) => ShellPage(location: s.uri.path, child: child),
      routes: [
        GoRoute(path: '/home', pageBuilder: (c, s) => _tab(s, const HomePage())),
        GoRoute(path: '/projects', pageBuilder: (c, s) => _tab(s, const ProjectsPage())),
        GoRoute(path: '/settings', pageBuilder: (c, s) => _tab(s, const SettingsPage())),
      ],
    ),
    GoRoute(
        path: '/import',
        pageBuilder: (c, s) => _page(s, ImportPage(zipBytes: s.extra! as Uint8List))),
    GoRoute(
        path: '/repo',
        pageBuilder: (c, s) => _page(s, ProjectDetailPage(repo: s.extra! as Repo))),
    GoRoute(path: '/assistant', pageBuilder: (c, s) => _page(s, AssistantPage(args: s.extra! as AssistantArgs))),
    GoRoute(path: '/inbox', pageBuilder: (c, s) => _page(s, const InboxPage())),
    GoRoute(path: '/ai', pageBuilder: (c, s) => _page(s, const AiPage())),
    GoRoute(path: '/premium', pageBuilder: (c, s) => _page(s, const PremiumPage())),
    GoRoute(path: '/about', pageBuilder: (c, s) => _page(s, const AboutPage())),
  ],
);
