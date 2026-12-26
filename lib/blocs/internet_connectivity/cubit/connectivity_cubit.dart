import 'dart:async';
import 'dart:developer';
import 'package:bloc/bloc.dart';
import 'package:connectivity_plus/connectivity_plus.dart';
part 'connectivity_state.dart';

class ConnectivityCubit extends Cubit<ConnectivityState> {
  StreamSubscription<List<ConnectivityResult>>? _subscription;
  ConnectivityCubit() : super(ConnectivityState.disconnected) {
    _subscription = Connectivity().onConnectivityChanged.listen((event) {
      _updateFromResults(event, source: 'change');
    });
    _checkInitialConnectivity();
  }

  void _updateFromResults(List<ConnectivityResult> results,
      {required String source}) {
    if (results.contains(ConnectivityResult.wifi) ||
        results.contains(ConnectivityResult.mobile) ||
        results.contains(ConnectivityResult.ethernet) ||
        results.contains(ConnectivityResult.bluetooth) ||
        results.contains(ConnectivityResult.vpn)) {
      emit(ConnectivityState.connected);
      log('Connected to network ($source): $results', name: 'ConnectivityCubit');
    } else {
      emit(ConnectivityState.disconnected);
      log('Disconnected from network ($source): $results',
          name: 'ConnectivityCubit');
    }
  }

  Future<void> _checkInitialConnectivity() async {
    try {
      final results = await Connectivity().checkConnectivity();
      if (!isClosed) {
        _updateFromResults(results, source: 'initial');
      }
    } catch (e) {
      log('Initial connectivity check failed: $e', name: 'ConnectivityCubit');
    }
  }
  @override
  Future<void> close() {
    _subscription?.cancel();
    return super.close();
  }
}
