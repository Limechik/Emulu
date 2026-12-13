package emulu;

import com.mascotcapsule.micro3d.v3.Effect3D;
import com.mascotcapsule.micro3d.v3.Figure;
import com.mascotcapsule.micro3d.v3.FigureLayout;
import com.mascotcapsule.micro3d.v3.Graphics3D;
import javax.microedition.lcdui.Graphics;
import javax.microedition.lcdui.Image;
import javax.microedition.midlet.MIDlet;

public final class MascotSmoke extends MIDlet {
    private final FigureLayout layout = new FigureLayout();
    private final Graphics3D engine = new Graphics3D();
    private final Effect3D effect = new Effect3D();
    private final int[] pixel = new int[1];

    protected void startApp() {
        Image target = Image.createImage(80, 61);
        Graphics graphics = target.getGraphics();
        graphics.setColor(0x0000ff);
        graphics.fillRect(0, 0, 80, 61);
        graphics.translate(7, 11);
        graphics.setClip(8, 4, 36, 31);
        layout.setParallelSize(80, 61);
        engine.bind(graphics);

        point(18, 14, 0xff0000, Graphics3D.PATTR_BLEND_HALF);
        point(4, 14, 0xffffff, Graphics3D.PATTR_BLEND_NORMAL);
        engine.flush();
        expect(target, 25, 25, 0x7b007b, "3D should blend over the MIDP image");
        expect(target, 11, 25, 0x0000ff, "3D should respect the translated clip");

        graphics.setColor(0x00ff00);
        graphics.fillRect(17, 13, 3, 3);
        point(18, 14, 0xff0000, Graphics3D.PATTR_BLEND_HALF);
        engine.flush();
        expect(target, 25, 25, 0x7b7b00, "2D between two 3D flushes should be visible");
        if (graphics.getTranslateX() != 7 || graphics.getTranslateY() != 11 ||
                graphics.getClipX() != 8 || graphics.getClipY() != 4 ||
                graphics.getClipWidth() != 36 || graphics.getClipHeight() != 31) {
            throw new IllegalStateException("3D changed the MIDP Graphics state");
        }

        Figure figure;
        try {
            figure = new Figure("model.mbac");
        } catch (Exception e) {
            throw new IllegalStateException("Could not load MBAC resource: " + e);
        }
        engine.drawFigure(figure, 28, 22, layout, effect);
        expect(target, 35, 33, 0x00ff00, "MBAC triangle did not render");
        figure.dispose();

        point(15, 25, 0xffffff, Graphics3D.PATTR_BLEND_NORMAL);
        engine.release(graphics);
        engine.bind(graphics);
        engine.flush();
        expect(target, 22, 36, 0x0000ff, "Unflushed primitives should be dropped on release");
        engine.release(graphics);
        engine.dispose();
        System.out.println("EMULU MASCOT OK");
        notifyDestroyed();
    }

    private void point(int x, int y, int color, int blend) {
        engine.renderPrimitives(null, x, y, layout, effect, Graphics3D.PRIMITVE_POINTS |
                Graphics3D.PDATA_COLOR_PER_FACE | blend, 1, new int[] {0, 0, 1},
                null, null, new int[] {color});
    }

    private void expect(Image target, int x, int y, int expected, String message) {
        target.getRGB(pixel, 0, 1, x, y, 1, 1);
        int color = pixel[0] & 0xffffff;
        if (color != expected) {
            throw new IllegalStateException(message + " (" + Integer.toHexString(color) + ")");
        }
    }

    protected void pauseApp() {}
    protected void destroyApp(boolean unconditional) {}
}
