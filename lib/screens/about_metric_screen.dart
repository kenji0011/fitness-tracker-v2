import 'package:flutter/material.dart';

import '../theme/app_colors.dart';
import '../widgets/tempo_sliver_header.dart';

@immutable
class AboutMetricSection {
  final String? heading;
  final String body;

  const AboutMetricSection({
    this.heading,
    required this.body,
  });
}

@immutable
class AboutMetricContent {
  final String linkLabel;
  final String pageTitle;
  final List<AboutMetricSection> sections;

  const AboutMetricContent({
    required this.linkLabel,
    required this.pageTitle,
    required this.sections,
  });

  static const AboutMetricContent calories = AboutMetricContent(
    linkLabel: 'About calories',
    pageTitle: 'About calories',
    sections: [
      AboutMetricSection(
        heading: 'Total calories',
        body: 'Total calories = resting calories + active calories.',
      ),
      AboutMetricSection(
        heading: 'Resting calories',
        body:
            'Resting calories refer to the number of calories burned when your body is completely at rest. It is estimated based on your daily resting metabolic rate (RMR), calculated from your age, height, weight, and sex.',
      ),
      AboutMetricSection(
        heading: 'Active calories',
        body:
            'Active calories refer to the energy consumed by physical activity. This consists of calories burned by structured workouts (like strength training, running, or cycling) and day-to-day movement.',
      ),
    ],
  );

  static const AboutMetricContent steps = AboutMetricContent(
    linkLabel: 'About steps',
    pageTitle: 'About steps',
    sections: [
      AboutMetricSection(
        heading: 'Daily steps',
        body:
            'Steps count the total strides you take throughout the day using your phone motion sensor when Live step counter is enabled, plus any manual entries you log.',
      ),
      AboutMetricSection(
        heading: 'Estimated distance',
        body:
            'Walking distance is estimated by multiplying your step count by your stride length, calculated from your profile height (or a standard 0.74 m stride when height is not set).',
      ),
      AboutMetricSection(
        heading: 'Why daily walking matters',
        body:
            'Consistent daily steps support cardiovascular health, improve recovery between strength sessions, and raise your daily energy expenditure with low joint stress.',
      ),
    ],
  );

  static const AboutMetricContent activeTime = AboutMetricContent(
    linkLabel: 'Learn more',
    pageTitle: 'Learn more',
    sections: [
      AboutMetricSection(
        body:
            '"Active time" records the minutes during which you engage in moderate- or high-intensity exercise.',
      ),
      AboutMetricSection(
        body:
            'Low-intensity idle movement does not count toward Active time. Moderate- to high-intensity exercise includes brisk walking, running, cycling, strength training, and structured Tempo workouts.',
      ),
      AboutMetricSection(
        body:
            'Engaging in 30–60 minutes of moderate-intensity exercise every day (at least 150 minutes per week) or 20–60 minutes of vigorous exercise (at least 75 minutes per week) has lasting positive effects on your cardiovascular fitness and recovery.',
      ),
    ],
  );

  static const AboutMetricContent sleep = AboutMetricContent(
    linkLabel: 'About sleep',
    pageTitle: 'About sleep',
    sections: [
      AboutMetricSection(
        heading: 'Sleep duration',
        body:
            'Sleep duration tracks the total hours of restorative sleep you log each night. Most active adults perform and recover best between 7 and 9 hours per night.',
      ),
      AboutMetricSection(
        heading: 'Recovery & muscle growth',
        body:
            'During deep sleep, your body releases growth hormones, repairs trained muscle fibers, consolidates motor skills, and restores nervous system readiness.',
      ),
      AboutMetricSection(
        heading: 'Consistency matters',
        body:
            'Keeping a steady bedtime and wake window helps stabilize circadian rhythm and keeps your weekly energy levels predictable.',
      ),
    ],
  );

  static const AboutMetricContent water = AboutMetricContent(
    linkLabel: 'About hydration',
    pageTitle: 'About hydration',
    sections: [
      AboutMetricSection(
        heading: 'Daily water intake',
        body:
            'Hydration tracks the total milliliters of water and fluids you log throughout the day across individual cups and entries.',
      ),
      AboutMetricSection(
        heading: 'Performance & focus',
        body:
            'Even mild dehydration of 1–2% body weight can reduce endurance, strength output, and concentration during workouts.',
      ),
      AboutMetricSection(
        heading: 'Pacing your intake',
        body:
            'Spreading hydration evenly across the day—starting with a glass after waking and sipping before and after training—supports optimal absorption.',
      ),
    ],
  );

  static const AboutMetricContent weight = AboutMetricContent(
    linkLabel: 'About weight & BMI',
    pageTitle: 'About weight & BMI',
    sections: [
      AboutMetricSection(
        heading: 'Body weight trends',
        body:
            'Daily scale weight fluctuates naturally due to hydration, sodium, glycogen storage, and meal timing. Focusing on weekly and monthly averages reveals your true direction.',
      ),
      AboutMetricSection(
        heading: 'Body Mass Index (BMI)',
        body:
            'BMI estimates body mass relative to height using weight (kg) divided by height squared (m²). While useful as a general reference, it does not distinguish between muscle mass and body fat.',
      ),
      AboutMetricSection(
        heading: 'Best weigh-in habits',
        body:
            'Weighing in under consistent conditions—such as in the morning after using the restroom and before eating—gives the cleanest week-to-week comparison.',
      ),
    ],
  );

  static const AboutMetricContent waist = AboutMetricContent(
    linkLabel: 'About waist',
    pageTitle: 'About waist',
    sections: [
      AboutMetricSection(
        heading: 'Waist circumference',
        body:
            'Waist circumference measures the distance around the narrowest part of your midsection, typically just above the navel.',
      ),
      AboutMetricSection(
        heading: 'Beyond scale weight',
        body:
            'Tracking waist measurements alongside body weight highlights body recomposition—such as losing fat while building lean muscle—even when the scale barely moves.',
      ),
    ],
  );
}

/// Clean full-screen editorial page matching Mi Fitness's "About calories" /
/// "Learn more" layout in both Light and Dark Mode.
class AboutMetricScreen extends StatelessWidget {
  final AboutMetricContent content;

  const AboutMetricScreen({
    super.key,
    required this.content,
  });

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final bottomPad = MediaQuery.paddingOf(context).bottom;

    return Scaffold(
      backgroundColor: c.scaffold,
      body: SafeArea(
        bottom: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 16, 4),
              child: Row(
                children: [
                  TempoGlassCircleButton(
                    icon: TempoBackChevron(color: c.textPrimary, size: 22),
                    tooltip: 'Back',
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
            ),
            Expanded(
              child: ListView(
                physics: const BouncingScrollPhysics(
                  parent: AlwaysScrollableScrollPhysics(),
                ),
                padding: EdgeInsets.fromLTRB(22, 10, 22, bottomPad + 36),
                children: [
                  Text(
                    content.pageTitle,
                    style: TextStyle(
                      color: c.textPrimary,
                      fontSize: 30,
                      fontWeight: FontWeight.w600,
                      letterSpacing: -0.65,
                      height: 1.15,
                    ),
                  ),
                  const SizedBox(height: 24),
                  for (int i = 0; i < content.sections.length; i++) ...[
                    if (content.sections[i].heading != null) ...[
                      Text(
                        content.sections[i].heading!,
                        style: TextStyle(
                          color: c.textPrimary,
                          fontSize: 16.5,
                          fontWeight: FontWeight.w600,
                          letterSpacing: -0.25,
                        ),
                      ),
                      const SizedBox(height: 8),
                    ],
                    Text(
                      content.sections[i].body,
                      style: TextStyle(
                        color: c.textSecondary,
                        fontSize: 14.5,
                        fontWeight: FontWeight.w400,
                        height: 1.55,
                      ),
                    ),
                    if (i < content.sections.length - 1)
                      const SizedBox(height: 22),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
