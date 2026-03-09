/// Sensor fusion engine that combines motion and voice detection scores
/// to determine when to trigger an SOS alert.
///
/// Uses weighted scoring with configurable threshold and cooldown period
/// to prevent alert spam while maintaining high sensitivity.
class FusionEngine {
  final double motionWeight;
  final double voiceWeight;
  final double threshold;
  final Duration cooldown;

  DateTime? _lastTrigger;
  double _currentScore = 0.0;

  FusionEngine({
    required this.motionWeight,
    required this.voiceWeight,
    required this.threshold,
    required this.cooldown,
  }) {
    assert(motionWeight + voiceWeight == 1.0, 'Weights must sum to 1.0');
    assert(
      threshold >= 0.0 && threshold <= 1.0,
      'Threshold must be between 0 and 1',
    );
  }

  /// Updates the fusion score with new sensor readings.
  /// Returns a decision indicating whether an alert should be triggered.
  FusionDecision update(double motionScore, double voiceScore) {
    // Normalize scores to 0-1 range
    final normalizedMotion = motionScore.clamp(0.0, 1.0);
    final normalizedVoice = voiceScore.clamp(0.0, 1.0);

    // Calculate weighted fusion score
    _currentScore =
        (normalizedMotion * motionWeight) + (normalizedVoice * voiceWeight);

    // Check if we're in cooldown period
    final now = DateTime.now();
    if (_lastTrigger != null) {
      final timeSinceLastTrigger = now.difference(_lastTrigger!);
      if (timeSinceLastTrigger < cooldown) {
        return FusionDecision(
          triggered: false,
          score: _currentScore,
          reason: 'cooldown',
        );
      }
    }

    // Check if score exceeds threshold
    if (_currentScore >= threshold) {
      _lastTrigger = now;
      return FusionDecision(
        triggered: true,
        score: _currentScore,
        reason: 'threshold_exceeded',
      );
    }

    return FusionDecision(
      triggered: false,
      score: _currentScore,
      reason: 'below_threshold',
    );
  }

  /// Gets the current fusion score without triggering.
  double get currentScore => _currentScore;

  /// Resets the cooldown timer (useful for testing or manual override).
  void resetCooldown() {
    _lastTrigger = null;
  }

  /// Gets time remaining in cooldown period, or null if not in cooldown.
  Duration? get cooldownRemaining {
    if (_lastTrigger == null) return null;
    final elapsed = DateTime.now().difference(_lastTrigger!);
    if (elapsed >= cooldown) return null;
    return cooldown - elapsed;
  }
}

/// Result of a fusion engine update.
class FusionDecision {
  /// Whether an alert should be triggered.
  final bool triggered;

  /// The current fusion score (0.0 to 1.0).
  final double score;

  /// Reason for the decision.
  final String reason;

  FusionDecision({
    required this.triggered,
    required this.score,
    required this.reason,
  });

  @override
  String toString() =>
      'FusionDecision(triggered: $triggered, score: ${score.toStringAsFixed(3)}, reason: $reason)';
}
