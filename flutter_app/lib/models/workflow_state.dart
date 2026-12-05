enum AppWorkflowState {
  online,
  lowNetworkPredicted,
  preparingOfflineRoute,
  offlineNavigation,
  networkRecovered,
  predictionUnavailable,
  routeTooShort,
}

extension AppWorkflowStateExtension on AppWorkflowState {
  String get label {
    switch (this) {
      case AppWorkflowState.online:
        return 'Online';
      case AppWorkflowState.lowNetworkPredicted:
        return 'Warning';
      case AppWorkflowState.preparingOfflineRoute:
        return 'Preparing Offline';
      case AppWorkflowState.offlineNavigation:
        return 'Offline Active';
      case AppWorkflowState.networkRecovered:
        return 'Recovered';
      case AppWorkflowState.predictionUnavailable:
        return 'AI Unavailable';
      case AppWorkflowState.routeTooShort:
        return 'Route Too Short';
    }
  }
}
