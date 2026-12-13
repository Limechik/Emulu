package emulu;

import java.io.DataInputStream;
import java.io.DataOutputStream;
import java.io.IOException;
import java.io.InterruptedIOException;
import javax.microedition.io.Connector;
import javax.microedition.io.Datagram;
import javax.microedition.io.ServerSocketConnection;
import javax.microedition.io.SocketConnection;
import javax.microedition.io.UDPDatagramConnection;

public final class NetworkSmoke {
    private static void check(boolean test, String description) {
        if (!test) throw new IllegalStateException(description);
    }

    private static void tcp() throws Exception {
        ServerSocketConnection server = (ServerSocketConnection)Connector.open("socket://:0", Connector.READ_WRITE, true);
        String url = "socket://localhost:" + server.getLocalPort();
        SocketConnection client = (SocketConnection)Connector.open(url, Connector.READ_WRITE, true);
        SocketConnection peer = (SocketConnection)server.acceptAndOpen();
        check(client.getLocalPort() == peer.getPort(), "Incorrect TCP peer port");
        check(client.getPort() == server.getLocalPort(), "Incorrect TCP destination port");
        check(client.getAddress().length() > 0 && peer.getLocalAddress().length() > 0, "Missing TCP addresses");

        client.setSocketOption(SocketConnection.DELAY, 0);
        client.setSocketOption(SocketConnection.KEEPALIVE, 1);
        check(client.getSocketOption(SocketConnection.DELAY) == 0, "TCP_NODELAY was not applied");
        check(client.getSocketOption(SocketConnection.KEEPALIVE) == 1, "SO_KEEPALIVE was not applied");

        DataInputStream clientIn = client.openDataInputStream();
        DataOutputStream clientOut = client.openDataOutputStream();
        DataInputStream peerIn = peer.openDataInputStream();
        DataOutputStream peerOut = peer.openDataOutputStream();
        client.close();
        clientOut.writeUTF("привет TCP");
        clientOut.close();
        check("привет TCP".equals(peerIn.readUTF()), "Bad TCP payload");
        check(peerIn.read() == -1, "Half-close did not signal EOF");
        peerOut.writeInt(51432);
        peerOut.close();
        check(clientIn.readInt() == 51432 && clientIn.read() == -1, "TCP input failed after output close");
        peerIn.close();
        clientIn.close();
        peer.close();

        DataOutputStream direct = Connector.openDataOutputStream(url);
        peer = (SocketConnection)server.acceptAndOpen();
        peerIn = peer.openDataInputStream();
        direct.writeByte(233);
        direct.close();
        check(peerIn.readUnsignedByte() == 233 && peerIn.read() == -1, "Connector stream helper lost its socket");
        peerIn.close();
        peer.close();

        DataInputStream directInput = Connector.openDataInputStream(url);
        peer = (SocketConnection)server.acceptAndOpen();
        peerOut = peer.openDataOutputStream();
        peerOut.writeShort(12345);
        peerOut.close();
        check(directInput.readShort() == 12345 && directInput.read() == -1, "Connector input helper lost its socket");
        directInput.close();
        peer.close();

        server.close();
        boolean refused = false;
        try {
            Connector.open(url).close();
        } catch (IOException expected) {
            refused = true;
        }
        check(refused, "Closed TCP listener accepted a new connection");
        System.out.println("EMULU TCP OK");
    }

    private static void udp() throws Exception {
        UDPDatagramConnection receiver = (UDPDatagramConnection)Connector.open("datagram://:0", Connector.READ_WRITE, true);
        UDPDatagramConnection sender = (UDPDatagramConnection)Connector.open(
                "datagram://127.0.0.1:" + receiver.getLocalPort(), Connector.READ_WRITE, true);
        Datagram payload = sender.newDatagram(64);
        payload.reset();
        payload.writeUTF("привет UDP");
        payload.writeInt(778899);
        sender.send(payload);

        Datagram input = receiver.newDatagram(80);
        input.setData(input.getData(), 4, 76);
        receiver.receive(input);
        check(input.getOffset() == 4 && input.getLength() == payload.getLength(), "Wrong UDP offset or length");
        check("привет UDP".equals(input.readUTF()) && input.readInt() == 778899, "Bad UDP payload");
        check(input.getAddress().startsWith("datagram://"), "Missing UDP sender address");

        Datagram reply = receiver.newDatagram(7);
        reply.setAddress(input);
        reply.reset();
        reply.write(new byte[] {1, 2, 3, 4, 5, 6, 7});
        receiver.send(reply);
        Datagram shortBuffer = sender.newDatagram(4);
        sender.receive(shortBuffer);
        check(shortBuffer.getLength() == 4 && shortBuffer.readInt() == 0x01020304, "Bad truncated UDP reply");

        payload.reset();
        sender.send(payload);
        input.reset();
        input.setLength(input.getData().length);
        receiver.receive(input);
        check(input.getLength() == 0, "Lost empty UDP datagram");
        receiver.close();
        sender.close();
        System.out.println("EMULU UDP OK");
    }

    private static void closeWhileReceiving() throws Exception {
        final UDPDatagramConnection connection = (UDPDatagramConnection)Connector.open("datagram://:0");
        final Datagram input = connection.newDatagram(64);
        final boolean[] stopped = new boolean[1];
        Thread reader = new Thread(new Runnable() {
            public void run() {
                try {
                    connection.receive(input);
                } catch (InterruptedIOException expected) {
                    stopped[0] = true;
                } catch (IOException e) {
                    throw new IllegalStateException(e.toString());
                }
            }
        });
        reader.start();
        Thread.sleep(100);
        connection.close();
        reader.join();
        check(stopped[0], "Closing UDP did not wake a blocked receive");
    }

    public static void main(String[] args) throws Exception {
        tcp();
        udp();
        closeWhileReceiving();
        System.out.println("EMULU NETWORK CLOSE OK");
    }
}
