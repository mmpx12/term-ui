package ohi.andre.consolelauncher.commands.main.raw;

import ohi.andre.consolelauncher.R;
import ohi.andre.consolelauncher.commands.CommandAbstraction;
import ohi.andre.consolelauncher.commands.ExecutePack;
import ohi.andre.consolelauncher.commands.main.MainPack;
import ohi.andre.consolelauncher.commands.main.specific.ParamCommand;
import ohi.andre.consolelauncher.managers.UnlockLog;
import ohi.andre.consolelauncher.tuils.Tuils;

public class unlock extends ParamCommand {

    private enum Param implements ohi.andre.consolelauncher.commands.main.Param {

        list {
            @Override
            public int[] args() {
                return new int[] {CommandAbstraction.INT};
            }

            @Override
            public String exec(ExecutePack pack) {
                Object value = pack.get();
                int count = value instanceof Integer ? (Integer) value : 0;
                return UnlockLog.format(pack.context, count);
            }

            @Override
            public String onNotArgEnough(ExecutePack pack, int n) {
                return UnlockLog.format(pack.context, 0);
            }

            @Override
            public String onArgNotFound(ExecutePack pack, int index) {
                return "Usage: unlock -list [count]. Omit the count to print every stored unlock.";
            }
        },
        set_max {
            @Override
            public String label() {
                return Tuils.MINUS + "set-max";
            }

            @Override
            public int[] args() {
                return new int[] {CommandAbstraction.INT};
            }

            @Override
            public String exec(ExecutePack pack) {
                Object value = pack.get();
                if (!(value instanceof Integer)) {
                    return "Usage: unlock -set-max [count]. Current max is " + UnlockLog.max() + ".";
                }
                int max = (Integer) value;
                if (max < 1) return "The unlock list max has to be at least 1.";
                UnlockLog.setMax(max);
                return "Unlock list max is " + UnlockLog.max() + ". The status line uses that number after the slash.";
            }

            @Override
            public String onNotArgEnough(ExecutePack pack, int n) {
                return "Usage: unlock -set-max [count]. Current max is " + UnlockLog.max() + ".";
            }

            @Override
            public String onArgNotFound(ExecutePack pack, int index) {
                return "Usage: unlock -set-max [count]. Current max is " + UnlockLog.max() + ".";
            }
        };

        @Override
        public int[] args() {
            return new int[0];
        }

        static Param get(String p) {
            p = p.toLowerCase();
            Param[] ps = values();
            for (Param p1 : ps)
                if (p.endsWith(p1.label()))
                    return p1;
            return null;
        }

        static String[] labels() {
            Param[] ps = values();
            String[] ss = new String[ps.length];
            for (int count = 0; count < ps.length; count++) {
                ss[count] = ps[count].label();
            }
            return ss;
        }

        @Override
        public String label() {
            return Tuils.MINUS + name();
        }

        @Override
        public String onArgNotFound(ExecutePack pack, int index) {
            return null;
        }

        @Override
        public String onNotArgEnough(ExecutePack pack, int n) {
            return null;
        }
    }

    @Override
    protected ohi.andre.consolelauncher.commands.main.Param paramForString(MainPack pack, String param) {
        return Param.get(param);
    }

    @Override
    protected String doThings(ExecutePack pack) {
        return null;
    }

    @Override
    public String[] params() {
        return Param.labels();
    }

    @Override
    public int priority() {
        return 3;
    }

    @Override
    public int helpRes() {
        return R.string.help_unlock;
    }
}
