enum NursingSide {
  left,
  right;

  NursingSide get other => this == left ? right : left;
}

enum NursingAction { pause, resume, switchSide, finish, discard }

/// Each saved segment is a duration. Only the running segment needs a clock,
/// so restoring a timer never depends on background ticks or a local time zone.
class NursingSession {
  const NursingSession._({
    required this.side,
    required this.left,
    required this.right,
    required this.runningSince,
    required this.inProgress,
    this.pausedOn,
  });

  factory NursingSession.start(NursingSide side, DateTime now) =>
      NursingSession._(
        side: side,
        left: Duration.zero,
        right: Duration.zero,
        runningSince: now,
        inProgress: true,
      );

  final NursingSide side;
  final Duration left;
  final Duration right;
  final DateTime? runningSince;
  final bool inProgress;
  final NursingSide? pausedOn;

  bool get paused => inProgress && runningSince == null;
  Duration get total => left + right;

  String get breastSide =>
      left > Duration.zero && right > Duration.zero ? 'both' : side.name;

  NursingSession at(DateTime now) {
    final since = runningSince;
    if (since == null || !now.isAfter(since)) return this;
    final elapsed = now.difference(since);
    return NursingSession._(
      side: side,
      left: side == NursingSide.left ? left + elapsed : left,
      right: side == NursingSide.right ? right + elapsed : right,
      runningSince: now,
      inProgress: inProgress,
    );
  }

  NursingSession apply(NursingAction action, DateTime now) {
    if (!inProgress) return this;
    final current = at(now);
    final done =
        action == NursingAction.finish || action == NursingAction.discard;
    final running = switch (action) {
      NursingAction.resume => true,
      NursingAction.switchSide => !paused,
      _ => false,
    };
    // A selection during a pause only becomes the last side on resume.
    final next = switch (action) {
      NursingAction.switchSide => side.other,
      NursingAction.finish || NursingAction.discard => pausedOn ?? side,
      _ => side,
    };
    return NursingSession._(
      side: next,
      left: current.left,
      right: current.right,
      runningSince: running ? now : null,
      inProgress: !done,
      pausedOn: !running && !done ? pausedOn ?? side : null,
    );
  }

  Map<String, Object> toJson() => {
    'in_progress': inProgress,
    'side': side.name,
    if (pausedOn != null) 'paused_on': pausedOn!.name,
    'left_ms': left.inMilliseconds,
    'right_ms': right.inMilliseconds,
    if (runningSince != null) 'since_ms': runningSince!.millisecondsSinceEpoch,
  };

  static NursingSession? fromJson(Object? value) {
    if (value is! Map<String, dynamic>) return null;
    NursingSide? parseSide(Object? code) => switch (code) {
      'left' => NursingSide.left,
      'right' => NursingSide.right,
      _ => null,
    };
    final side = parseSide(value['side']);
    final left = value['left_ms'];
    final right = value['right_ms'];
    final active = value['in_progress'];
    final since = value['since_ms'];
    if (side == null ||
        active is! bool ||
        left is! int ||
        left < 0 ||
        right is! int ||
        right < 0 ||
        (since is int && since.abs() > 8640000000000000)) {
      return null;
    }
    return NursingSession._(
      side: side,
      left: Duration(milliseconds: left),
      right: Duration(milliseconds: right),
      inProgress: active,
      pausedOn: parseSide(value['paused_on']),
      runningSince: active && since is int
          ? DateTime.fromMillisecondsSinceEpoch(since, isUtc: true)
          : null,
    );
  }
}
