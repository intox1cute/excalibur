package bh.platform.net
{
   import bh.platform.Hooks;

   public final class RoomNet
   {
      public static const PACKET:int = 11017;


      private static var registered:Boolean = false;

      public function RoomNet()
      {
      }

      public static function register() : void
      {
         if(registered)
         {
            return;
         }
         registered = true;
         Hooks.packetReceived.add(onPacket);
      }

      private static function onPacket(packet:Object) : Boolean
      {
         return packet != null && packet.type == PACKET;
      }
   }
}
