package emulu;

import javax.microedition.lcdui.Canvas;
import javax.microedition.lcdui.Display;
import javax.microedition.lcdui.Graphics;
import javax.microedition.media.Manager;
import javax.microedition.midlet.MIDlet;
import javax.microedition.rms.RecordStore;

public final class EmuluDemo extends MIDlet {
    private Screen screen;
    private int launches;
    private int x, y;
    private boolean centered;

    protected void startApp() {
        if (screen == null) {
            launches = incrementLaunches();
            System.out.println("EMULU START " + launches);
            String descriptor = getAppProperty("Emulu-Smoke");
            if (descriptor != null) System.out.println("EMULU " + descriptor);
            screen = new Screen();
        } else {
            System.out.println("EMULU RESUME");
        }
        Display.getDisplay(this).setCurrent(screen);
        screen.repaint();
    }

    protected void pauseApp() {
        System.out.println("EMULU PAUSE");
    }

    protected void destroyApp(boolean unconditional) {
        System.out.println("EMULU STOP");
    }

    private int incrementLaunches() {
        RecordStore store = null;
        try {
            store = RecordStore.openRecordStore("launches", true);
            int next = 1;
            if (store.getNumRecords() == 0) {
                store.addRecord(new byte[] {1}, 0, 1);
            } else {
                byte[] value = store.getRecord(1);
                next = ((value[0] & 255) % 254) + 1;
                value[0] = (byte) next;
                store.setRecord(1, value, 0, 1);
            }
            return next;
        } catch (Exception e) {
            System.out.println("EMULU RMS " + e);
            return 0;
        } finally {
            if (store != null) {
                try {
                    store.closeRecordStore();
                } catch (Exception ignored) {
                }
            }
        }
    }

    private final class Screen extends Canvas {
        Screen() {
            setFullScreenMode(true);
        }

        protected void paint(Graphics g) {
            int w = getWidth(), h = getHeight();
            if (!centered) {
                x = w / 2;
                y = h / 2;
                centered = true;
            }
            g.setColor(0x10232b);
            g.fillRect(0, 0, w, h);
            g.setColor(0x2a434e);
            for (int i = 0; i < w; i += 16) g.drawLine(i, 0, i, h);
            for (int i = 0; i < h; i += 16) g.drawLine(0, i, w, i);
            g.setColor(0x66e0c5);
            g.fillArc(x - 9, y - 9, 18, 18, 0, 360);
            g.setColor(0xeff8f5);
            g.drawString("EMULU", w / 2, 8, Graphics.TOP | Graphics.HCENTER);
            g.drawString("Launches: " + launches, w / 2, h - 24, Graphics.TOP | Graphics.HCENTER);
        }

        protected void keyPressed(int code) {
            int action = getGameAction(code);
            if (action == UP) move(x, y - 8);
            else if (action == DOWN) move(x, y + 8);
            else if (action == LEFT) move(x - 8, y);
            else if (action == RIGHT) move(x + 8, y);
            else if (action == FIRE) {
                try {
                    Manager.playTone(72, 220, 80);
                    System.out.println("EMULU FIRE");
                } catch (Exception e) {
                    System.out.println("EMULU AUDIO " + e);
                }
            }
        }

        protected void keyRepeated(int code) {
            keyPressed(code);
        }

        protected void pointerPressed(int px, int py) {
            move(px, py);
            System.out.println("EMULU POINTER " + px + "," + py);
        }

        protected void pointerDragged(int px, int py) {
            move(px, py);
        }

        private void move(int px, int py) {
            x = Math.max(9, Math.min(getWidth() - 9, px));
            y = Math.max(9, Math.min(getHeight() - 9, py));
            repaint();
        }
    }
}
