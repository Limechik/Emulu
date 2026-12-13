package javax.microedition.io;

import java.io.DataInputStream;
import java.io.DataOutputStream;
import java.io.IOException;
import java.io.InputStream;
import java.io.InterruptedIOException;
import java.io.OutputStream;
import nanojava.Sockets;

final class PlatformSocket implements SocketConnection {
    private int handle;
    private final int mode;
    private final boolean timeouts;
    private boolean closed, inputOpened, outputOpened, reading, writing;

    PlatformSocket(int handle, int mode, boolean timeouts) {
        this.handle = handle;
        this.mode = mode;
        this.timeouts = timeouts;
    }

    private int connection() throws IOException {
        if (closed) throw new IOException("Socket connection closed");
        return handle;
    }

    private int stream(boolean output) throws IOException {
        if (output ? !writing : !reading) throw new InterruptedIOException("Socket stream closed");
        return handle;
    }

    public String getLocalAddress() throws IOException { return Sockets.address(connection(), true); }
    public String getAddress() throws IOException { return Sockets.address(connection(), false); }
    public int getLocalPort() throws IOException { return NetworkAddress.checked(Sockets.port(connection(), true)); }
    public int getPort() throws IOException { return NetworkAddress.checked(Sockets.port(connection(), false)); }

    private void checkOption(byte option) {
        if (option < DELAY || option > SNDBUF) throw new IllegalArgumentException("Unknown socket option");
    }

    public int getSocketOption(byte option) throws IOException {
        checkOption(option);
        return NetworkAddress.checked(Sockets.option(connection(), option, -1));
    }

    public void setSocketOption(byte option, int value) throws IOException {
        checkOption(option);
        if (value < 0 || ((option == RCVBUF || option == SNDBUF) && value == 0)) {
            throw new IllegalArgumentException("Invalid socket option value");
        }
        if ((option == DELAY || option == KEEPALIVE) && value > 1) value = 1;
        NetworkAddress.checked(Sockets.option(connection(), option, value));
    }

    public synchronized InputStream openInputStream() throws IOException {
        connection();
        if ((mode & Connector.READ) == 0 || inputOpened) throw new IOException("Input stream unavailable");
        InputStream input = new InputStream() {
            private final byte[] single = new byte[1];

            public synchronized int read() throws IOException {
                return read(single, 0, 1) < 0 ? -1 : single[0] & 255;
            }

            public synchronized int read(byte[] bytes, int offset, int length) throws IOException {
                NetworkAddress.checkRange(bytes, offset, length);
                stream(false);
                if (length == 0) return 0;
                long deadline = NetworkAddress.deadline(timeouts);
                int result;
                while ((result = Sockets.read(stream(false), bytes, offset, length)) == Sockets.AGAIN) {
                    NetworkAddress.waitForIO(deadline);
                }
                NetworkAddress.checked(result);
                return result == 0 ? -1 : result;
            }

            public int available() throws IOException {
                return NetworkAddress.checked(Sockets.available(stream(false)));
            }

            public void close() {
                closeStream(false);
            }
        };
        inputOpened = reading = true;
        return input;
    }

    public DataInputStream openDataInputStream() throws IOException {
        return new DataInputStream(openInputStream());
    }

    public synchronized OutputStream openOutputStream() throws IOException {
        connection();
        if ((mode & Connector.WRITE) == 0 || outputOpened) throw new IOException("Output stream unavailable");
        OutputStream output = new OutputStream() {
            private final byte[] single = new byte[1];

            public synchronized void write(int value) throws IOException {
                single[0] = (byte)value;
                write(single, 0, 1);
            }

            public synchronized void write(byte[] bytes, int offset, int length) throws IOException {
                NetworkAddress.checkRange(bytes, offset, length);
                stream(true);
                int sent = 0;
                try {
                    while (sent < length) {
                        long deadline = NetworkAddress.deadline(timeouts);
                        int count;
                        while ((count = Sockets.write(stream(true), bytes, offset + sent, length - sent)) == Sockets.AGAIN) {
                            NetworkAddress.waitForIO(deadline);
                        }
                        if (NetworkAddress.checked(count) == 0) throw new IOException("Socket write stalled");
                        sent += count;
                    }
                } catch (InterruptedIOException e) {
                    e.bytesTransferred = sent;
                    throw e;
                }
            }

            public void close() {
                closeStream(true);
            }
        };
        outputOpened = writing = true;
        return output;
    }

    public DataOutputStream openDataOutputStream() throws IOException {
        return new DataOutputStream(openOutputStream());
    }

    private synchronized void closeStream(boolean output) {
        if (output ? writing : reading) {
            if (output) writing = false;
            else reading = false;
            Sockets.closeSide(handle, output);
            release();
        }
    }

    public synchronized void close() {
        closed = true;
        release();
    }

    private void release() {
        if (closed && !reading && !writing && handle != 0) {
            Sockets.close(handle);
            handle = 0;
        }
    }
}
