package dev.nimvello.app_updates;

import com.google.android.play.core.appupdate.AppUpdateInfo;
import com.google.android.play.core.appupdate.AppUpdateManager;
import com.google.android.play.core.appupdate.AppUpdateManagerFactory;
import com.google.android.play.core.install.InstallException;
import com.google.android.play.core.install.model.AppUpdateType;
import com.google.android.play.core.install.model.InstallErrorCode;
import com.google.android.play.core.install.model.InstallStatus;
import com.google.android.play.core.install.model.UpdateAvailability;
import io.flutter.embedding.engine.plugins.FlutterPlugin;
import io.flutter.plugin.common.MethodCall;
import io.flutter.plugin.common.MethodChannel;
import java.util.Collections;
import java.util.HashMap;
import java.util.Map;

public final class NimvelloAppUpdatesPlugin
    implements FlutterPlugin, MethodChannel.MethodCallHandler {
  private MethodChannel channel;
  private AppUpdateManager manager;

  @Override
  public void onAttachedToEngine(FlutterPluginBinding binding) {
    manager = AppUpdateManagerFactory.create(binding.getApplicationContext());
    channel = new MethodChannel(binding.getBinaryMessenger(), "dev.nimvello/app_updates");
    channel.setMethodCallHandler(this);
  }

  @Override
  public void onDetachedFromEngine(FlutterPluginBinding binding) {
    channel.setMethodCallHandler(null);
  }

  @Override
  public void onMethodCall(MethodCall call, MethodChannel.Result result) {
    if (!call.method.equals("check")) {
      result.notImplemented();
      return;
    }
    manager.getAppUpdateInfo()
        .addOnSuccessListener(info -> reportCheck(info, result))
        .addOnFailureListener(error -> {
          if (error instanceof InstallException) {
            int code = ((InstallException) error).getErrorCode();
            if (code == InstallErrorCode.ERROR_APP_NOT_OWNED
                || code == InstallErrorCode.ERROR_PLAY_STORE_NOT_FOUND
                || code == InstallErrorCode.ERROR_API_NOT_AVAILABLE) {
              result.success(Collections.singletonMap("status", "unsupported"));
              return;
            }
          }
          result.error("play_check_failed", error.getMessage(), null);
        });
  }

  private void reportCheck(AppUpdateInfo info, MethodChannel.Result result) {
    String status;
    boolean canUpdate = false;
    switch (info.installStatus()) {
      case InstallStatus.DOWNLOADED:
        status = "readyToInstall";
        canUpdate = true;
        break;
      case InstallStatus.PENDING:
      case InstallStatus.DOWNLOADING:
      case InstallStatus.INSTALLING:
        status = "downloading";
        break;
      default:
        switch (info.updateAvailability()) {
          case UpdateAvailability.UPDATE_AVAILABLE:
          case UpdateAvailability.DEVELOPER_TRIGGERED_UPDATE_IN_PROGRESS:
            status = "available";
            canUpdate = info.isUpdateTypeAllowed(AppUpdateType.FLEXIBLE);
            break;
          case UpdateAvailability.UPDATE_NOT_AVAILABLE:
            status = "upToDate";
            break;
          default:
            result.error("play_check_failed", "Google Play returned unknown update availability.", null);
            return;
        }
    }
    Map<String, Object> data = new HashMap<>();
    data.put("status", status);
    data.put("canUpdateInApp", canUpdate);
    if (!status.equals("upToDate") && info.availableVersionCode() > 0) {
      data.put("version", Integer.toString(info.availableVersionCode()));
    }
    result.success(data);
  }
}
