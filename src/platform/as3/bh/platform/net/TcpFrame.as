package bh.platform.net
{
   import flash.utils.ByteArray;

   public final class TcpFrame
   {
      public function TcpFrame()
      {
      }

      public static function encode(packet:NetPacket) : ByteArray
      {
         var out:ByteArray = new ByteArray();
         var type:uint = uint(packet.type);
         var first:Boolean = LinkUpdater.RequireRecipient(packet);
         var second:Boolean = LinkUpdater.RequireSender(packet);
         out.writeShort(first || second ? type | 0x8000 : type);
         if(first)
         {
            out.writeUnsignedInt(packet.recipient);
         }
         else if(second)
         {
            out.writeUnsignedInt(packet.sender);
         }
         var payload:ByteArray = packet.payload.mByteList;
         out.writeShort(payload.length);
         out.writeBytes(payload);
         out.position = 0;
         return out;
      }

      public static function decode(bytes:ByteArray) : NetPacket
      {
         var start:uint = bytes.position;
         if(bytes.bytesAvailable < 2)
         {
            return null;
         }
         var type:uint = bytes.readUnsignedShort();
         var extra:uint = 0;
         if((type & 0x8000) != 0)
         {
            if(bytes.bytesAvailable < 4)
            {
               bytes.position = start;
               return null;
            }
            extra = bytes.readUnsignedInt();
         }
         if(bytes.bytesAvailable < 2)
         {
            bytes.position = start;
            return null;
         }
         var length:uint = bytes.readUnsignedShort();
         if(bytes.bytesAvailable < length)
         {
            bytes.position = start;
            return null;
         }
         var payload:ByteArray = new ByteArray();
         if(length != 0)
         {
            bytes.readBytes(payload,0,length);
         }
         var packet:NetPacket = new NetPacket(type & 0x7FFF,payload);
         packet.SetRecipient(extra);
         return packet;
      }
   }
}
