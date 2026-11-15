import 'package:flutter_bloc/flutter_bloc.dart';

import '../data/alert.dart';
import '../data/alert_service.dart';

abstract class AlertState {
  const AlertState();
}

class AlertInitial extends AlertState {
  const AlertInitial();
}

class AlertLoading extends AlertState {
  const AlertLoading();
}

class AlertLoaded extends AlertState {
  final List<Alert> alerts;
  final int unreadCount;
  const AlertLoaded(this.alerts, this.unreadCount);
}

class AlertError extends AlertState {
  final String message;
  const AlertError(this.message);
}

class AlertCubit extends Cubit<AlertState> {
  AlertCubit(this._service) : super(const AlertInitial());

  final AlertService _service;

  Future<void> load() async {
    emit(const AlertLoading());
    await _fetch();
  }

  Future<void> refresh() => _fetch();

  Future<void> markRead(String id) async {
    try {
      await _service.markRead(id);
      await _fetch();
    } catch (_) {
      emit(const AlertError('Không thể đánh dấu đã xem'));
    }
  }

  Future<void> _fetch() async {
    try {
      final alerts = await _service.getAlerts();
      emit(AlertLoaded(alerts, alerts.where((a) => !a.isRead).length));
    } catch (_) {
      emit(const AlertError('Không thể tải cảnh báo'));
    }
  }
}
