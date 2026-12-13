public final class TestHeapFragmentation {
    private static byte[] scratch;
    private static byte[] marker;
    private static byte[] live;
    private static byte[] medium;
    private static byte[][] markers;

    public static void main(String[] args) {
        reuseSmallerGap();
        reclaimTemporaryResources();
    }

    private static void reuseSmallerGap() {
        scratch = new byte[1500 * 1024];
        marker = new byte[64 * 1024];
        live = new byte[3500 * 1024];
        marker[0] = 17;
        live[0] = 23;
        scratch = null;
        System.gc();

        medium = new byte[1400 * 1024];
        medium[0] = 29;
        byte[] image = new byte[2500 * 1024];
        image[image.length - 1] = 31;
        check(marker[0] == 17 && live[0] == 23 && medium[0] == 29 && image[image.length - 1] == 31);

        marker = null;
        live = null;
        medium = null;
        System.out.println("large allocation fits after GC");
    }

    private static void reclaimTemporaryResources() {
        System.gc();
        markers = new byte[96][];
        for (int i = 0; i < markers.length; i++) {
            scratch = new byte[160 * 1024];
            markers[i] = new byte[64];
            markers[i][0] = (byte)i;
        }
        scratch = null;
        byte[] image = new byte[370000];
        image[image.length - 1] = 37;
        for (int i = 0; i < markers.length; i++) {
            check(markers[i][0] == (byte)i);
        }
        check(image[image.length - 1] == 37);
        System.out.println("large resource loads after temporary allocations");
    }

    private static void check(boolean value) {
        if (!value) {
            throw new IllegalStateException("heap data changed");
        }
    }
}
