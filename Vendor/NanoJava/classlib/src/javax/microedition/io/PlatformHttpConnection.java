package javax.microedition.io;

import java.io.ByteArrayInputStream;
import java.io.ByteArrayOutputStream;
import java.io.DataInputStream;
import java.io.DataOutputStream;
import java.io.IOException;
import java.io.InputStream;
import java.io.InterruptedIOException;
import java.io.OutputStream;
import java.util.Vector;
import nanojava.HttpTransport;

final class PlatformHttpConnection implements HttpConnection {
    private static final int MAX_REQUEST_BYTES = 1024 * 1024;
    private final String url;
    private final String protocol, host, file, ref, query;
    private final int port, mode;
    private final Vector requestFields = new Vector();
    private final Vector responseFields = new Vector();
    private ByteArrayOutputStream payload;
    private byte[] response;
    private String method = GET;
    private boolean closed, sent, inputOpened;
    private int code;
    private IOException error;

    PlatformHttpConnection(String url, int mode) throws IOException {
        this.url = url;
        this.mode = mode;
        try {
            protocol = HttpTransport.urlPart(url, 0);
            host = HttpTransport.urlPart(url, 1);
            file = HttpTransport.urlPart(url, 2);
            ref = HttpTransport.urlPart(url, 3);
            query = HttpTransport.urlPart(url, 4);
            String specified = HttpTransport.urlPart(url, 5);
            port = specified == null ? ("https".equals(protocol) ? 443 : 80) : Integer.parseInt(specified);
        } catch (LinkageError e) {
            throw new ConnectionNotFoundException("HTTP transport unavailable");
        }
        if (host == null || host.length() == 0 || port < 1 || port > 65535) {
            throw new IllegalArgumentException("Invalid HTTP URL");
        }
    }

    public String getURL() { return url; }
    public String getProtocol() { return protocol; }
    public String getHost() { return host; }
    public String getFile() { return file; }
    public String getRef() { return ref; }
    public String getQuery() { return query; }
    public int getPort() { return port; }
    public synchronized String getRequestMethod() { return method; }

    private void checkOpen() throws IOException {
        if (closed) throw new IOException("Connection closed");
    }

    private void checkConfigurable() throws IOException {
        checkOpen();
        if (sent) throw new IOException("Request already sent");
    }

    public synchronized void setRequestMethod(String value) throws IOException {
        checkConfigurable();
        if (!GET.equals(value) && !POST.equals(value) && !HEAD.equals(value)) {
            throw new IOException("Unsupported request method");
        }
        method = value;
    }

    private static int fieldIndex(Vector fields, String name) {
        for (int i = 0; i < fields.size(); i += 2) {
            if (((String) fields.elementAt(i)).equalsIgnoreCase(name)) return i + 1;
        }
        return -1;
    }

    public synchronized String getRequestProperty(String key) {
        int index = fieldIndex(requestFields, key);
        return index < 0 ? null : (String) requestFields.elementAt(index);
    }

    public synchronized void setRequestProperty(String key, String value) throws IOException {
        checkConfigurable();
        if (key == null || value == null) throw new NullPointerException();
        if (key.length() == 0 || key.length() > 256 || value.length() > 8192 ||
                key.indexOf(':') >= 0 || key.indexOf(' ') >= 0 || key.indexOf('\t') >= 0 ||
                key.indexOf('\n') >= 0 || key.indexOf('\r') >= 0 ||
                value.indexOf('\n') >= 0 || value.indexOf('\r') >= 0) {
            throw new IllegalArgumentException("Invalid HTTP header");
        }
        int index = fieldIndex(requestFields, key);
        if (index >= 0) {
            requestFields.setElementAt(value, index);
        } else {
            if (requestFields.size() >= 128) throw new IOException("Too many request headers");
            requestFields.addElement(key);
            requestFields.addElement(value);
        }
    }

    private void connect() throws IOException {
        checkOpen();
        if (error != null) throw error;
        if (sent) {
            if (response == null) throw new IOException("HTTP request failed");
            return;
        }

        sent = true;
        String[] fields = new String[requestFields.size()];
        requestFields.copyInto(fields);
        int request = HttpTransport.begin(url, method, fields, payload == null ? null : payload.toByteArray());
        payload = null;
        if (request <= 0) {
            error = new IOException("Could not start HTTP request");
            throw error;
        }
        try {
            while (!HttpTransport.ready(request)) {
                try {
                    Thread.sleep(25);
                } catch (InterruptedException interrupted) {
                    throw new InterruptedIOException("HTTP request interrupted");
                }
            }
            String problem = HttpTransport.error(request);
            if (problem != null) throw new IOException(problem);
            code = HttpTransport.status(request);
            int count = HttpTransport.fieldCount(request);
            for (int i = 0; i < count; i++) {
                responseFields.addElement(HttpTransport.field(request, i, true));
                responseFields.addElement(HttpTransport.field(request, i, false));
            }
            response = HttpTransport.body(request);
            if (response == null) throw new IOException("Missing response");
        } catch (IOException failure) {
            error = failure;
            throw failure;
        } finally {
            HttpTransport.cancel(request);
        }
    }

    public synchronized int getResponseCode() throws IOException {
        connect();
        return code;
    }

    public synchronized String getResponseMessage() throws IOException {
        connect();
        return getHeaderField(0);
    }

    public synchronized String getHeaderField(String name) throws IOException {
        connect();
        if (name == null) return getHeaderField(0);
        int index = fieldIndex(responseFields, name);
        return index < 0 ? null : (String) responseFields.elementAt(index);
    }

    public synchronized String getHeaderField(int index) throws IOException {
        connect();
        if (index < 0 || index >= responseFields.size() / 2) return null;
        return (String) responseFields.elementAt(2 * index + 1);
    }

    public synchronized String getHeaderFieldKey(int index) throws IOException {
        connect();
        if (index <= 0 || index >= responseFields.size() / 2) return null;
        return (String) responseFields.elementAt(2 * index);
    }

    public int getHeaderFieldInt(String name, int fallback) throws IOException {
        String value = getHeaderField(name);
        if (value == null) return fallback;
        try {
            return Integer.parseInt(value);
        } catch (NumberFormatException e) {
            return fallback;
        }
    }

    public long getHeaderFieldDate(String name, long fallback) throws IOException {
        String value = getHeaderField(name);
        return value == null ? fallback : HttpTransport.date(value, fallback);
    }

    public long getExpiration() throws IOException { return getHeaderFieldDate("Expires", 0); }
    public long getDate() throws IOException { return getHeaderFieldDate("Date", 0); }
    public long getLastModified() throws IOException { return getHeaderFieldDate("Last-Modified", 0); }

    public String getType() {
        try {
            return getHeaderField("Content-Type");
        } catch (IOException e) {
            return null;
        }
    }

    public String getEncoding() {
        try {
            return getHeaderField("Content-Encoding");
        } catch (IOException e) {
            return null;
        }
    }

    public long getLength() {
        try {
            String value = getHeaderField("Content-Length");
            return value == null ? -1 : Long.parseLong(value);
        } catch (IOException e) {
            return -1;
        } catch (NumberFormatException e) {
            return -1;
        }
    }

    public synchronized InputStream openInputStream() throws IOException {
        if ((mode & Connector.READ) == 0) throw new IOException("Connection is write-only");
        if (inputOpened) throw new IOException("Input already opened");
        connect();
        inputOpened = true;
        return new ByteArrayInputStream(response);
    }

    public DataInputStream openDataInputStream() throws IOException {
        return new DataInputStream(openInputStream());
    }

    public synchronized OutputStream openOutputStream() throws IOException {
        checkConfigurable();
        if ((mode & Connector.WRITE) == 0) throw new IOException("Connection is read-only");
        if (payload != null) throw new IOException("Output already opened");
        payload = new ByteArrayOutputStream();
        return new OutputStream() {
            private boolean finished;

            public void write(int value) throws IOException {
                synchronized (PlatformHttpConnection.this) {
                    checkRoom(1);
                    payload.write(value);
                }
            }

            public void write(byte[] values, int offset, int length) throws IOException {
                if (values == null) throw new NullPointerException();
                if (offset < 0 || length < 0 || offset > values.length - length) throw new IndexOutOfBoundsException();
                synchronized (PlatformHttpConnection.this) {
                    checkRoom(length);
                    payload.write(values, offset, length);
                }
            }

            private void checkRoom(int length) throws IOException {
                checkConfigurable();
                if (finished) throw new IOException("Output closed");
                if (length > MAX_REQUEST_BYTES - payload.size()) throw new IOException("Request body too large");
            }

            public void close() throws IOException {
                synchronized (PlatformHttpConnection.this) {
                    if (finished) return;
                    finished = true;
                    if (!closed) connect();
                }
            }
        };
    }

    public DataOutputStream openDataOutputStream() throws IOException {
        return new DataOutputStream(openOutputStream());
    }

    public synchronized void close() throws IOException {
        if (closed) return;
        try {
            if (!sent && payload != null) connect();
        } finally {
            closed = true;
            payload = null;
            response = null;
        }
    }
}
