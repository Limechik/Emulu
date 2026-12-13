package nanojava;

/** Platform transport used by MIDP HTTP connections. */
public final class HttpTransport {
    private HttpTransport() {}

    public static native String urlPart(String url, int part);
    public static native int begin(String url, String method, String[] fields, byte[] body);
    public static native boolean ready(int id);
    public static native int status(int id);
    public static native String field(int id, int index, boolean name);
    public static native int fieldCount(int id);
    public static native byte[] body(int id);
    public static native String error(int id);
    public static native void cancel(int id);
    public static native long date(String value, long fallback);
}
