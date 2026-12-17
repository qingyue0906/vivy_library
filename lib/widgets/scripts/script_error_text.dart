import '../../models/script_runtime.dart';
import '../../models/script_requirements.dart';
import '../../models/script_run.dart';
import '../../services/scripts/python_runtime_service.dart';
import '../../services/scripts/script_runner.dart';
import '../../services/translations.dart';

String pythonRuntimeErrorText(PythonRuntimeException e) {
  switch (e.code) {
    case 'autoNotFound':
      return Strings.t('pythonErrorAutoNotFound');
    case 'managedMissing':
      return Strings.tn('pythonErrorManagedMissing', {'path': e.detail});
    case 'managedInvalid':
      return Strings.tn('pythonErrorManagedInvalid', {'detail': e.detail});
    case 'customMissing':
      return Strings.tn('pythonErrorCustomMissing', {'path': e.detail});
    case 'customInvalid':
      return Strings.tn('pythonErrorCustomInvalid', {'detail': e.detail});
    case 'unsupportedVersion':
      return Strings.tn('pythonErrorUnsupportedVersion', {'version': e.detail});
    case 'runtimeBusy':
      return Strings.t('pythonErrorRuntimeBusy');
    default:
      return e.detail.isEmpty ? e.code : '${e.code}: ${e.detail}';
  }
}

String pythonDownloadErrorText(Object e) {
  if (e is PythonDownloadCancelled) return Strings.t('pythonDownloadCancelled');
  if (e is PythonRuntimeException) return pythonRuntimeErrorText(e);
  if (e is PythonDownloadException) {
    switch (e.code) {
      case 'catalogEmpty':
        return Strings.t('pythonErrorCatalogEmpty');
      case 'unsupportedPlatform':
        return Strings.t('pythonErrorUnsupportedPlatform');
      case 'unsupportedVersion':
        return Strings.tn('pythonErrorUnsupportedVersion', {'version': e.detail});
      case 'versionExists':
        return Strings.t('pythonErrorVersionExists');
      case 'runtimeBusy':
        return Strings.t('pythonErrorRuntimeBusy');
      case 'downloadBusy':
        return Strings.t('pythonErrorDownloadBusy');
      case 'blockedUrl':
        return Strings.t('pythonErrorBlockedUrl');
      case 'pipBootstrapFailed':
        return Strings.tn('pythonErrorPipBootstrap', {'detail': e.detail});
      case 'pipMissingAfterSetup':
        return Strings.t('pythonErrorPipMissingAfterSetup');
      case 'versionMismatch':
        return Strings.tn('pythonErrorVersionMismatch', {'detail': e.detail});
      case 'httpStatus':
        return Strings.tn('pythonErrorHttpStatus', {'detail': e.detail});
      case 'unsafeArchive':
      case 'archiveTooLarge':
      case 'responseTooLarge':
        return Strings.tn('pythonErrorBadArchive', {'detail': e.detail});
      default:
        return '${e.code}: ${e.detail}';
    }
  }
  return '$e';
}

String scriptDependencyErrorText(Object e) {
  if (e is ScriptDependencyException) {
    switch (e.code) {
      case 'scriptBusy':
        return Strings.t('scriptBusy');
      case 'pipMissing':
        return Strings.t('scriptPipMissing');
      default:
        return e.detail.isEmpty ? e.code : '${e.code}: ${e.detail}';
    }
  }
  return '$e';
}

String scriptRunErrorText(Object e) {
  if (e is ScriptBusyException) return Strings.t('scriptBusy');
  if (e is ScriptRunException) {
    if (e.code == 'launchFailed') {
      return Strings.tn('scriptLaunchFailed', {'error': e.detail});
    }
    if (e.code == 'terminalUnsupported') {
      return Strings.t('scriptTerminalUnsupported');
    }
    return e.detail.isEmpty ? e.code : '${e.code}: ${e.detail}';
  }
  return '$e';
}
