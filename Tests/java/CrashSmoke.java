package emulu;

import javax.microedition.midlet.MIDlet;

public final class CrashSmoke extends MIDlet {
    protected void startApp() {
        System.out.println("EMULU before VM crash");
        fail();
    }

    private void fail() {
        throw new IllegalStateException("Emulu crash test");
    }

    protected void pauseApp() {}
    protected void destroyApp(boolean unconditional) {}
}
