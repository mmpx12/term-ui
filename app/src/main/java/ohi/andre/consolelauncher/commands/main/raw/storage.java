package ohi.andre.consolelauncher.commands.main.raw;

import ohi.andre.consolelauncher.LauncherActivity;
import ohi.andre.consolelauncher.R;
import ohi.andre.consolelauncher.commands.CommandAbstraction;
import ohi.andre.consolelauncher.commands.ExecutePack;

public class storage implements CommandAbstraction {

    @Override
    public String exec(ExecutePack pack) {
        if (pack.context instanceof LauncherActivity) {
            ((LauncherActivity) pack.context).openAllFilesSettings();
        }
        return "All files access is under Settings > Apps > Special app access > All files access. It does not appear in the normal permission list.";
    }

    @Override
    public int[] argType() {
        return new int[0];
    }

    @Override
    public int priority() {
        return 2;
    }

    @Override
    public int helpRes() {
        return R.string.help_storage;
    }

    @Override
    public String onNotArgEnough(ExecutePack info, int nArgs) {
        return null;
    }

    @Override
    public String onArgNotFound(ExecutePack info, int index) {
        return null;
    }
}
