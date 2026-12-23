import local.mobydick.app.ScanKt;
import java.util.Objects;
import com.google.zxing.*;
import com.google.zxing.common.*;
import java.util.*;

public class ScanChecks {
 static void check(String input,String expected){
  if(!Objects.equals(ScanKt.isbn(input),expected))throw new AssertionError(input);
 }
 public static void main(String[] args)throws Exception{
  check("ISBN: 978-7-5366-9293-0","9787536692930");
  check("9787536692939",null);
  check("ISBN-13: 978-7-5366-9293-0","9787536692930");
  check("0-306-40615-2","9780306406157");
  check("0-8044-2957-X","9780804429573");
  check("0-8044-2957-1",null);
  check("https://book.douban.com/isbn/9787544253994/","9787544253994");
  for(BarcodeFormat fmt:List.of(BarcodeFormat.EAN_13,BarcodeFormat.QR_CODE)){
   String isbn="9787536692930";
   int w=720,h=1280;
   BitMatrix pixels=new MultiFormatWriter().encode(isbn,fmt,580,fmt==BarcodeFormat.EAN_13?160:580);
   byte[] upright=new byte[w*h],sensor=new byte[w*h];
   Arrays.fill(upright,(byte)255);
   for(int i=0;i<pixels.getWidth();i++)for(int j=0;j<pixels.getHeight();j++)
    if(pixels.get(i,j))upright[(j+340)*w+i+70]=0;
   for(int i=0;i<w;i++)for(int j=0;j<h;j++)sensor[(w-1-i)*h+j]=upright[j*w+i];
   if(!isbn.equals(ScanKt.decodeFrame(sensor,h,w,true)) ||
      !isbn.equals(ScanKt.decodeFrame(upright,w,h,false)))throw new AssertionError(fmt);
  }
  System.out.println("ISBN validation and synthetic QR / EAN-13 checks OK");
 }
}
