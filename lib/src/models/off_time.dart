import 'dart:typed_data';

import 'package:antinote_api/antinote_api.dart';
import 'package:antinote_api/src/helpers/localization.dart';

typedef OnTimePeriod = ({DateTime start, DateTime end});

enum OffPeriodType { grades, homework, communication }

typedef OffPeriodBoundary = ({OffPeriodType type, DateTime at});

final class const OffTimeParameters({
  required final bool gradesPauseActive,
  required final int gradesHour,
  required final int gradesDelay,

  required final bool homeworkPauseActive,
  required final int homeworkStartHour,
  required final int homeworkEndHour,

  required final bool communicationPauseActive,
  required final Set<String> communicationRawBusinessDays,
  required final Set<int> communicationBusinessDays,
  required final Set<String> communicationRawWeekend,
  required final Set<int> communicationWeekend,
  required final bool communicationHolidays,
  required final int communicationStartHour,
  required final int communicationEndHour,
}) with VisualIdMixin {
  factory decode(RemoteSession session, Map<String, dynamic> nav) {
    final grades = nav.mGo('notes');
    final homework = nav.mGo('taf');
    final communication = nav.mGo('messagerie');

    return OffTimeParameters(
      gradesPauseActive: grades != null,
      gradesHour: grades?.get('heurePublicationNote') ?? 0,
      gradesDelay:
          grades?.get('nombreJoursDecalagePublicationNote') ??
          session.instance.defaultPublicationInterval,

      homeworkPauseActive: homework != null,
      homeworkStartHour:
          homework?.get('heureDebutDesactivationPublication') ?? 0,
      homeworkEndHour: homework?.get('heureFinDesactivationPublication') ?? 0,

      communicationPauseActive: communication != null,
      communicationRawBusinessDays:
          communication?.getL<String>('listeJoursOuvresDeconnexion').toSet() ??
          <String>{},
      communicationBusinessDays:
          communication
              ?.getL<String>('listeJoursOuvresDeconnexion')
              .map((day) => weekday(day)!)
              .toSet() ??
          {},
      communicationRawWeekend:
          communication
              ?.getL<String>('listeJoursNonOuvresDeconnexion')
              .toSet() ??
          <String>{},
      communicationWeekend:
          communication
              ?.getL<String>('listeJoursNonOuvresDeconnexion')
              .map((day) => weekday(day)!)
              .toSet() ??
          {},
      communicationHolidays:
          communication?.getB('avecJourFerieDeconnexion') ?? false,
      communicationStartHour: communication?.get('heureAvantDeconnexion') ?? 0,
      communicationEndHour: communication?.get('heureApresDeconnexion') ?? 0,
    );
  }

  @override
  CacheType? get cacheType => .UNIQUE;

  @override
  SerialObjectId? get overrideSerialId => .offPeriod;

  @override
  Iterable<Uint8List?> collectVisualIdData() sync* {}

  OnTimePeriod? homeworkOnTime(Date date) {
    if (!homeworkPauseActive) {
      return (
        start: date.copyWith(hour: 0),
        end: date.add(const Duration(days: 1)),
      );
    }

    return (
      start: date.copyWith(hour: homeworkEndHour),
      end: date.copyWith(hour: homeworkStartHour),
    );
  }

  OnTimePeriod? communicationOnTime(Date date, RemoteSession session) {
    if (!communicationPauseActive) {
      return (
        start: date.copyWith(hour: 0),
        end: date.add(const Duration(days: 1)),
      );
    }

    if (communicationHolidays &&
        session.instance.holidays.any((element) => element.contains(date))) {
      return null;
    }

    if (communicationWeekend.contains(date.weekday)) {
      return null;
    }

    if (communicationBusinessDays.contains(date.weekday)) {
      return (
        start: date.copyWith(hour: communicationEndHour),
        end: date.copyWith(hour: communicationStartHour),
      );
    }

    return (
      start: date.copyWith(hour: 0),
      end: date.add(const Duration(days: 1)),
    );
  }

  List<OffPeriodBoundary> nextOffPeriodStarts(
    DateTime after,
    RemoteSession session,
  ) {
    final boundaries = <OffPeriodBoundary>[];

    if (homeworkPauseActive) {
      boundaries.add((
        type: .homework,
        at: _nextDailyOccurrence(after, homeworkStartHour),
      ));
    }

    if (communicationPauseActive) {
      final nextBoundary = _nextCommunicationBoundary(
        after,
        session,
        isStart: true,
      );
      if (nextBoundary != null) {
        boundaries.add((type: .communication, at: nextBoundary));
      }
    }

    boundaries.sort((a, b) => a.at.compareTo(b.at));
    return boundaries;
  }

  List<OffPeriodBoundary> nextOffPeriodEnds(
    DateTime after,
    RemoteSession session,
  ) {
    final boundaries = <OffPeriodBoundary>[];

    boundaries.add((
      type: .grades,
      at: _nextDailyOccurrence(after, gradesPauseActive ? gradesHour : 0),
    ));

    if (homeworkPauseActive) {
      boundaries.add((
        type: .homework,
        at: _nextDailyOccurrence(after, homeworkEndHour),
      ));
    }

    if (communicationPauseActive) {
      final nextBoundary = _nextCommunicationBoundary(
        after,
        session,
        isStart: false,
      );
      if (nextBoundary != null) {
        boundaries.add((type: .communication, at: nextBoundary));
      }
    }

    boundaries.sort((a, b) => a.at.compareTo(b.at));
    return boundaries;
  }

  DateTime _nextDailyOccurrence(DateTime after, int hour) {
    final today = after.copyWith(
      hour: hour,
      minute: 0,
      second: 0,
      millisecond: 0,
      microsecond: 0,
    );

    return today.isAfter(after) ? today : today.add(const Duration(days: 1));
  }

  DateTime? _nextCommunicationBoundary(
    DateTime after,
    RemoteSession session, {
    required bool isStart,
  }) {
    final boundaries = <DateTime>[];
    final holidays = communicationHolidays
        ? session.instance.holidays
        : const <Holiday>[];
    final firstDayOffset = isStart ? 0 : -1;

    for (var offset = firstDayOffset; offset <= 7; offset++) {
      final day = after.toDay().add(.new(days: offset));
      if (holidays.any((holiday) => holiday.contains(day))) continue;

      if (communicationWeekend.contains(day.weekday)) {
        final boundary = isStart ? day : day.add(const .new(days: 1));
        if (boundary.isAfter(after)) boundaries.add(boundary);
      } else if (communicationBusinessDays.contains(day.weekday)) {
        final boundary = day.copyWith(
          hour: isStart ? communicationStartHour : communicationEndHour,
        );
        final occursNextDay = communicationStartHour > communicationEndHour;
        final adjustedBoundary = !isStart && occursNextDay
            ? boundary.add(const .new(days: 1))
            : boundary;
        if (adjustedBoundary.isAfter(after)) {
          boundaries.add(adjustedBoundary);
        }
      }
    }

    if (communicationHolidays) {
      for (final holiday in holidays) {
        final boundary = isStart
            ? holiday.startDate.toDay()
            : holiday.endDate.toDay().add(const .new(days: 1));
        if (boundary.isAfter(after)) boundaries.add(boundary);
      }
    }

    if (boundaries.isEmpty) return null;
    boundaries.sort();
    return boundaries.first;
  }
}
