package javax.microedition.io;

import java.io.DataInputStream;
import java.io.DataOutputStream;
import java.io.EOFException;
import java.io.IOException;
import java.io.InputStream;
import java.io.InterruptedIOException;
import java.io.OutputStream;
import nanojava.Sockets;

final class PlatformDatagrams implements UDPDatagramConnection {
    private static final int MAX_LENGTH = 65507;

    private int handle;
    private int peer;
    private String peerAddress;
    private final Object sendLock = new Object();
    private final String defaultAddress;
    private final int mode;
    private final boolean timeouts;

    PlatformDatagrams(NetworkAddress address, int mode, boolean timeouts) throws IOException {
        defaultAddress = address.host.length() == 0 ? null : address.datagramURL();
        handle = NetworkAddress.checked(Sockets.bind(defaultAddress == null ? address.port : 0, false));
        this.mode = mode;
        this.timeouts = timeouts;
    }

    private int connection() throws IOException {
        if (handle == 0) throw new InterruptedIOException("Datagram connection closed");
        return handle;
    }

    public String getLocalAddress() throws IOException { return Sockets.address(connection(), true); }
    public int getLocalPort() throws IOException { return NetworkAddress.checked(Sockets.port(connection(), true)); }
    public int getMaximumLength() throws IOException { connection(); return MAX_LENGTH; }
    public int getNominalLength() throws IOException { connection(); return 512; }

    private static NetworkAddress destination(String uri) {
        if (uri == null || !uri.toLowerCase().startsWith("datagram://")) {
            throw new IllegalArgumentException("Missing datagram address");
        }
        return NetworkAddress.parse(uri, false);
    }

    public void send(Datagram packet) throws IOException {
        connection();
        if ((mode & Connector.WRITE) == 0) throw new IOException("Datagram connection is read-only");
        byte[] bytes = packet.getData();
        int offset = packet.getOffset(), length = packet.getLength();
        NetworkAddress.checkRange(bytes, offset, length);
        if (length > MAX_LENGTH) throw new IOException("Datagram too large");
        synchronized (sendLock) {
            String address = packet.getAddress();
            int target = peerFor(address);
            long deadline = NetworkAddress.deadline(timeouts);
            int result;
            while ((result = Sockets.send(connection(), target, bytes, offset, length)) == Sockets.AGAIN) {
                NetworkAddress.waitForIO(deadline);
            }
            if (NetworkAddress.checked(result) != length) throw new IOException("Incomplete datagram");
        }
    }

    private int peerFor(String address) throws IOException {
        synchronized (this) {
            connection();
            if (peer != 0 && peerAddress.equals(address)) return peer;
        }
        int resolved = destination(address).connect(false);
        synchronized (this) {
            if (handle == 0) {
                Sockets.close(resolved);
                throw new InterruptedIOException("Datagram connection closed");
            }
            Sockets.close(peer);
            peer = resolved;
            peerAddress = address;
            return peer;
        }
    }

    public void receive(Datagram packet) throws IOException {
        connection();
        if ((mode & Connector.READ) == 0) throw new IOException("Datagram connection is write-only");
        byte[] bytes = packet.getData();
        int offset = packet.getOffset(), length = packet.getLength();
        NetworkAddress.checkRange(bytes, offset, length);
        String[] source = new String[1];
        long deadline = NetworkAddress.deadline(timeouts);
        int result;
        while ((result = Sockets.receive(connection(), bytes, offset, length, source)) == Sockets.AGAIN) {
            NetworkAddress.waitForIO(deadline);
        }
        packet.setLength(NetworkAddress.checked(result));
        packet.setAddress(source[0]);
    }

    public Datagram newDatagram(int size) throws IOException { return newDatagram(size, defaultAddress); }

    public Datagram newDatagram(int size, String address) throws IOException {
        if (size < 0 || size > MAX_LENGTH) throw new IllegalArgumentException("Invalid datagram size");
        return newDatagram(new byte[size], size, address);
    }

    public Datagram newDatagram(byte[] bytes, int size) throws IOException {
        return newDatagram(bytes, size, defaultAddress);
    }

    public Datagram newDatagram(byte[] bytes, int size, String address) throws IOException {
        connection();
        Packet packet = new Packet(new Buffer());
        packet.setData(bytes, 0, size);
        if (address != null) packet.setAddress(address);
        return packet;
    }

    public synchronized void close() {
        Sockets.close(handle);
        Sockets.close(peer);
        handle = peer = 0;
        peerAddress = null;
    }

    private static final class Buffer extends InputStream {
        byte[] bytes;
        int offset, length, cursor;

        public int read() {
            return cursor < length ? bytes[offset + cursor++] & 255 : -1;
        }

        public int read(byte[] destination, int start, int count) {
            NetworkAddress.checkRange(destination, start, count);
            if (count == 0) return 0;
            if (cursor >= length) return -1;
            int n = Math.min(count, length - cursor);
            System.arraycopy(bytes, offset + cursor, destination, start, n);
            cursor += n;
            return n;
        }

        void reserve(int count) throws EOFException {
            int capacity = Math.min(bytes.length - offset, MAX_LENGTH);
            if (count > capacity - cursor) throw new EOFException("Datagram buffer full");
        }

        void advance(int count) {
            cursor += count;
            length = Math.max(length, cursor);
        }
    }

    private static final class Packet extends DataInputStream implements Datagram {
        private final Buffer buffer;
        private final DataOutputStream output;
        private String address;

        Packet(final Buffer buffer) {
            super(buffer);
            this.buffer = buffer;
            output = new DataOutputStream(new OutputStream() {
                public void write(int value) throws IOException {
                    buffer.reserve(1);
                    buffer.bytes[buffer.offset + buffer.cursor] = (byte)value;
                    buffer.advance(1);
                }

                public void write(byte[] bytes, int offset, int length) throws IOException {
                    NetworkAddress.checkRange(bytes, offset, length);
                    buffer.reserve(length);
                    System.arraycopy(bytes, offset, buffer.bytes, buffer.offset + buffer.cursor, length);
                    buffer.advance(length);
                }
            });
        }

        public String getAddress() { return address; }
        public byte[] getData() { return buffer.bytes; }
        public int getOffset() { return buffer.offset; }
        public int getLength() { return buffer.length; }

        public void setAddress(String value) throws IOException {
            destination(value);
            address = value;
        }

        public void setAddress(Datagram reference) {
            address = reference.getAddress();
        }

        public void setLength(int length) {
            if (length < 0 || length > MAX_LENGTH || length > buffer.bytes.length - buffer.offset) {
                throw new IllegalArgumentException("Invalid datagram length");
            }
            buffer.length = length;
        }

        public void setData(byte[] bytes, int offset, int length) {
            if (bytes == null || offset < 0 || length < 0 || length > MAX_LENGTH || offset > bytes.length - length) {
                throw new IllegalArgumentException("Invalid datagram buffer");
            }
            buffer.bytes = bytes;
            buffer.offset = offset;
            buffer.length = length;
            buffer.cursor = 0;
        }

        public void reset() {
            buffer.offset = buffer.length = buffer.cursor = 0;
        }

        public void write(int value) throws IOException { output.write(value); }
        public void write(byte[] bytes) throws IOException { output.write(bytes, 0, bytes.length); }
        public void write(byte[] bytes, int offset, int length) throws IOException { output.write(bytes, offset, length); }
        public void writeBoolean(boolean value) throws IOException { output.writeBoolean(value); }
        public void writeByte(int value) throws IOException { output.writeByte(value); }
        public void writeShort(int value) throws IOException { output.writeShort(value); }
        public void writeChar(int value) throws IOException { output.writeChar(value); }
        public void writeInt(int value) throws IOException { output.writeInt(value); }
        public void writeLong(long value) throws IOException { output.writeLong(value); }
        public void writeFloat(float value) throws IOException { output.writeFloat(value); }
        public void writeDouble(double value) throws IOException { output.writeDouble(value); }
        public void writeChars(String value) throws IOException { output.writeChars(value); }
        public void writeUTF(String value) throws IOException { output.writeUTF(value); }
    }
}
