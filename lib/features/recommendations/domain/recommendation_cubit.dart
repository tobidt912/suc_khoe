import 'package:flutter_bloc/flutter_bloc.dart';

import '../data/recommendation.dart';
import '../data/recommendation_service.dart';

abstract class RecommendationState {
  const RecommendationState();
}

class RecommendationInitial extends RecommendationState {
  const RecommendationInitial();
}

class RecommendationLoading extends RecommendationState {
  const RecommendationLoading();
}

class RecommendationLoaded extends RecommendationState {
  final List<Recommendation> recommendations;
  final int unreadCount;
  const RecommendationLoaded(this.recommendations, this.unreadCount);
}

class RecommendationError extends RecommendationState {
  final String message;
  const RecommendationError(this.message);
}

class RecommendationCubit extends Cubit<RecommendationState> {
  RecommendationCubit(this._service, this._userId)
    : super(const RecommendationInitial());

  final RecommendationService _service;
  final String? Function() _userId;

  RecommendationService get service => _service;

  Future<void> load() async {
    emit(const RecommendationLoading());
    await _fetch();
  }

  /// Sinh lại đề xuất theo luật rồi tải danh sách.
  Future<void> refresh() async {
    try {
      final uid = _userId();
      if (uid != null) await _service.generateRecommendations(uid);
      await _fetch();
    } catch (_) {
      emit(const RecommendationError('Không thể cập nhật đề xuất'));
    }
  }

  Future<void> markRead(String id) async {
    try {
      await _service.markRead(id);
      await _fetch();
    } catch (_) {
      emit(const RecommendationError('Không thể đánh dấu đã đọc'));
    }
  }

  Future<void> _fetch() async {
    try {
      final list = await _service.getRecommendations();
      emit(RecommendationLoaded(list, list.where((r) => !r.isRead).length));
    } catch (_) {
      emit(const RecommendationError('Không thể tải đề xuất'));
    }
  }
}
