import 'dart:async';

import 'package:balaji_points/core/design/app_radius.dart';
import 'package:balaji_points/core/design/app_spacing.dart';
import 'package:balaji_points/core/logger.dart';
import 'package:balaji_points/services/festival/festival_service.dart';
import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';

class FestivalGreetingCard extends StatefulWidget {
  const FestivalGreetingCard({super.key, this.service});

  final FestivalService? service;

  @override
  State<FestivalGreetingCard> createState() => _FestivalGreetingCardState();
}

class _FestivalGreetingCardState extends State<FestivalGreetingCard> {
  late final FestivalService _service;
  late String _dateKey;
  late int _year;
  late Stream<List<PublishedFestival>> _events;
  late final Timer _dateRefreshTimer;
  bool _loggedStreamError = false;

  @override
  void initState() {
    super.initState();
    _service = widget.service ?? FestivalService();
    _resetStream();
    _dateRefreshTimer = Timer.periodic(
      const Duration(minutes: 1),
      (_) => _refreshDate(),
    );
  }

  void _resetStream() {
    _dateKey = FestivalService.indiaDateKey();
    _year = int.parse(_dateKey.substring(0, 4));
    _events = _service.watchToday(_year);
  }

  void _refreshDate() {
    final date = FestivalService.indiaDateKey();
    if (date == _dateKey || !mounted) return;
    setState(() {
      _dateKey = date;
      _year = int.parse(date.substring(0, 4));
      _events = _service.watchToday(_year);
      _loggedStreamError = false;
    });
  }

  Future<void> _share(PublishedFestival event, bool isTamil) async {
    final title = isTamil ? event.nameTa : event.nameEn;
    final greeting = isTamil ? event.greetingTa : event.greetingEn;
    try {
      await SharePlus.instance.share(
        ShareParams(text: '$title\n$greeting\n\nBalaji Points'),
      );
    } catch (error) {
      AppLogger.error('Failed to share festival greeting', error);
    }
  }

  @override
  void dispose() {
    _dateRefreshTimer.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<List<PublishedFestival>>(
      stream: _events,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          if (!_loggedStreamError) {
            _loggedStreamError = true;
            AppLogger.error(
              'Failed to load today festival greeting',
              snapshot.error,
            );
          }
          return const SizedBox.shrink();
        }
        final events = snapshot.data ?? const <PublishedFestival>[];
        if (events.isEmpty) return const SizedBox.shrink();

        final isTamil = Localizations.localeOf(context).languageCode == 'ta';
        final colors = Theme.of(context).colorScheme;
        return Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, AppSpacing.md),
          child: SizedBox(
            height: 108,
            child: PageView.builder(
              itemCount: events.length,
              itemBuilder: (context, index) {
                final event = events[index];
                return Semantics(
                  label: isTamil
                      ? '${event.nameTa}. ${event.greetingTa}'
                      : '${event.nameEn}. ${event.greetingEn}',
                  child: Container(
                    decoration: BoxDecoration(
                      color: colors.primaryContainer,
                      borderRadius: AppRadius.forCard,
                      border: Border.all(
                        color: colors.primary.withValues(alpha: 0.18),
                      ),
                    ),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                    child: Row(
                      children: [
                        Icon(
                          Icons.celebration_rounded,
                          size: 30,
                          color: colors.primary,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                isTamil ? event.nameTa : event.nameEn,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: Theme.of(context).textTheme.titleSmall
                                    ?.copyWith(fontWeight: FontWeight.w700),
                              ),
                              const SizedBox(height: 3),
                              Text(
                                isTamil ? event.greetingTa : event.greetingEn,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: Theme.of(context).textTheme.bodySmall,
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          tooltip: isTamil ? 'பகிர்' : 'Share greeting',
                          onPressed: () => _share(event, isTamil),
                          icon: const Icon(Icons.share_outlined, size: 20),
                          visualDensity: VisualDensity.compact,
                          constraints: const BoxConstraints(
                            minWidth: 36,
                            minHeight: 36,
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        );
      },
    );
  }
}
