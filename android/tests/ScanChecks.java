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
  check("0-306-40615-2","9780306406157");
  check("0-8044-2957-X","9780804429573");
  check("0-8044-2957-1",null);
  check("https://book.douban.com/isbn/9787544253994/","9787544253994");
  for(BarcodeFormat fmt:List.of(BarcodeFormat.EAN_13,BarcodeFormat.QR_CODE)){
   int side=480;
   String isbn="9787536692930";
   BitMatrix pixels=new MultiFormatWriter().encode(isbn,fmt,side,side);
   byte[] luminance=new byte[side*side];
   for(int i=0;i<luminance.length;i++)luminance[i]=pixels.get(i%side,i/side)?0:(byte)255;
   LuminanceSource src=new PlanarYUVLuminanceSource(luminance,side,side,0,0,side,side,false);
   Result result=new MultiFormatReader().decode(new BinaryBitmap(new HybridBinarizer(src)),Map.of(DecodeHintType.TRY_HARDER,true,DecodeHintType.POSSIBLE_FORMATS,List.of(fmt)));
   check(result.getText(),isbn);
  }
  System.out.println("ISBN validation and synthetic QR / EAN-13 checks OK");
 }
}
