package bh.platform.net
{
   import flash.utils.ByteArray;
   import flash.utils.Dictionary;

   public final class CheckpointExtras
   {
      private static var kept:Dictionary = new Dictionary(true);
      public static var edgeFlags:Boolean = true;
      public static var savedCount:uint = 0;
      public static var restoredCount:uint = 0;
      public static var missing:uint = 0;
      public static var trimmed:uint = 0;

      public function CheckpointExtras()
      {
      }

      public static function reset() : void
      {
         kept = new Dictionary(true);
         savedCount = restoredCount = missing = trimmed = 0;
      }

      public static function saved(store:Object, checkpoint:Object) : void
      {
         if(!SimRandom.active || !(checkpoint is SavedEntityState))
         {
            return;
         }
         var bytes:ByteArray = checkpoint.mByteArray as ByteArray;
         if(bytes != null && bytes.length > bytes.position)
         {
            bytes.length = bytes.position;
            trimmed++;
         }
         if(!edgeFlags)
         {
            return;
         }
         var core:Object = Object(GameApp.mainInstance).game;
         if(core == null)
         {
            return;
         }
         var players:Object = core.mEntities;
         for(var i:int = 0; i < int(players.length); i++)
         {
            var p:Object = players[i];
            if(p.mSavedStates == store)
            {
               kept[checkpoint] = (p.var_7556 ? 1 : 0) | (p.var_7913 ? 2 : 0) | (p.mbCosmetic_IsFalling ? 4 : 0) | (p.mbCosmetic_IsLanding ? 8 : 0) | (p.mbCosmetic_NewJump ? 16 : 0);
               savedCount++;
               return;
            }
         }
      }

      public static function restored(checkpoint:Object, player:Object) : void
      {
         if(!edgeFlags || !SimRandom.active)
         {
            return;
         }
         var v:* = kept[checkpoint];
         if(v === undefined)
         {
            missing++;
            return;
         }
         player.var_7556 = (uint(v) & 1) != 0;
         player.var_7913 = (uint(v) & 2) != 0;
         player.mbCosmetic_IsFalling = (uint(v) & 4) != 0;
         player.mbCosmetic_IsLanding = (uint(v) & 8) != 0;
         player.mbCosmetic_NewJump = (uint(v) & 16) != 0;
         restoredCount++;
      }

      public static function summary() : String
      {
         return "checkpoints: " + trimmed + " cut to their length, edge flags " + (edgeFlags ? savedCount + " saved, " + restoredCount + " restored" + (missing > 0 ? ", " + missing + " MISSING" : "") : "off");
      }
   }
}
