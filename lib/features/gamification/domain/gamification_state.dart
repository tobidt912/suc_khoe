import '../data/gamification_models.dart';

/// Trạng thái quản lý bởi [GamificationCubit].
class GamificationState {
  const GamificationState({
    this.isLoading = false,
    this.hasLoaded = false,
    this.catalogChallenges = const [],
    this.completedHistory = const [],
    this.achievements = const [],
    this.stats = const GamificationStats.empty(),
    this.newlyUnlockedAchievements = const [],
    this.newlyCompletedChallenges = const [],
    this.errorMessage,
  });

  final bool isLoading;
  final bool hasLoaded;

  /// Toàn bộ danh mục thử thách hiện hành (kèm tiến độ nếu đã tham gia / hoàn thành chu kỳ này).
  final List<ChallengeView> catalogChallenges;

  /// Lịch sử tất cả các lượt thử thách đã hoàn thành (mới nhất trước).
  final List<ChallengeView> completedHistory;

  /// Toàn bộ danh mục huy chương 4 hạng kèm trạng thái mở khóa & tiến độ.
  final List<AchievementView> achievements;

  /// Thống kê tổng hợp (chuỗi ngày, điểm, số thử thách, đếm 4 hạng huy chương).
  final GamificationStats stats;

  /// Danh sách huy chương vừa mới mở khóa (chờ [GamificationUnlockListener] hiển thị).
  final List<Achievement> newlyUnlockedAchievements;

  /// Danh sách thử thách vừa mới hoàn thành (chờ [GamificationUnlockListener] hiển thị).
  final List<ChallengeProgress> newlyCompletedChallenges;

  final String? errorMessage;

  List<ChallengeView> get activeChallenges =>
      catalogChallenges.where((c) => c.isActive).toList();

  List<ChallengeView> get availableChallenges =>
      catalogChallenges.where((c) => !c.isJoined).toList();

  List<AchievementView> get unlockedAchievements =>
      achievements.where((a) => a.isUnlocked).toList();

  List<AchievementView> get lockedAchievements =>
      achievements.where((a) => !a.isUnlocked).toList();

  /// Huy chương đã mở khóa sắp xếp mới nhất trước.
  List<AchievementView> get recentUnlockedAchievements {
    final list = unlockedAchievements
      ..sort((a, b) {
        final atA = a.unlockedAt ?? DateTime.fromMillisecondsSinceEpoch(0);
        final atB = b.unlockedAt ?? DateTime.fromMillisecondsSinceEpoch(0);
        return atB.compareTo(atA);
      });
    return list;
  }

  /// Huy chương chưa mở khóa gần chạm đích nhất lên đầu (hiệu ứng Goal-Gradient).
  List<AchievementView> get closestLockedAchievements {
    final list = lockedAchievements
      ..sort((a, b) => b.progressRatio.compareTo(a.progressRatio));
    return list;
  }

  /// Thử thách nổi bật để hiện trên Dashboard / Vận động (ưu tiên đang chạy sát đích nhất).
  ChallengeView? get featuredChallenge {
    final active = activeChallenges;
    if (active.isNotEmpty) {
      active.sort((a, b) => b.ratio.compareTo(a.ratio));
      return active.first;
    }
    if (catalogChallenges.isNotEmpty) {
      return catalogChallenges.first;
    }
    return null;
  }

  /// Thử thách vận động nổi bật cho `ActivityScreen`.
  ChallengeView? get featuredActivityChallenge {
    final active = activeChallenges
        .where(
          (c) =>
              c.definition.category == ChallengeCategory.steps ||
              c.definition.category == ChallengeCategory.distance,
        )
        .toList();
    if (active.isNotEmpty) {
      active.sort((a, b) => b.ratio.compareTo(a.ratio));
      return active.first;
    }
    return featuredChallenge;
  }

  bool get hasPendingNotifications =>
      newlyUnlockedAchievements.isNotEmpty ||
      newlyCompletedChallenges.isNotEmpty;

  GamificationState copyWith({
    bool? isLoading,
    bool? hasLoaded,
    List<ChallengeView>? catalogChallenges,
    List<ChallengeView>? completedHistory,
    List<AchievementView>? achievements,
    GamificationStats? stats,
    List<Achievement>? newlyUnlockedAchievements,
    List<ChallengeProgress>? newlyCompletedChallenges,
    String? errorMessage,
    bool clearError = false,
  }) {
    return GamificationState(
      isLoading: isLoading ?? this.isLoading,
      hasLoaded: hasLoaded ?? this.hasLoaded,
      catalogChallenges: catalogChallenges ?? this.catalogChallenges,
      completedHistory: completedHistory ?? this.completedHistory,
      achievements: achievements ?? this.achievements,
      stats: stats ?? this.stats,
      newlyUnlockedAchievements:
          newlyUnlockedAchievements ?? this.newlyUnlockedAchievements,
      newlyCompletedChallenges:
          newlyCompletedChallenges ?? this.newlyCompletedChallenges,
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
    );
  }
}
