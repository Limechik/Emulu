package nanojava;

/** Nonblocking operations serviced by the native network transport. */
public final class Sockets {
    public static final int AGAIN = -2;

    private Sockets() {}

    public static native int resolve(String host, int port, boolean stream);
    public static native int bind(int port, boolean listener);
    public static native int poll(int handle);
    public static native int accept(int handle);
    public static native int read(int handle, byte[] bytes, int offset, int length);
    public static native int write(int handle, byte[] bytes, int offset, int length);
    public static native int available(int handle);
    public static native void closeSide(int handle, boolean output);
    public static native void close(int handle);
    public static native int option(int handle, int option, int value);
    public static native int port(int handle, boolean local);
    public static native String address(int handle, boolean local) throws java.io.IOException;
    public static native int send(int handle, int peer, byte[] bytes, int offset, int length);
    public static native int receive(int handle, byte[] bytes, int offset, int length, String[] sender);
    public static native String message(int error);
}
