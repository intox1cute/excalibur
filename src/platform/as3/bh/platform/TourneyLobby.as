package bh.platform
{
   public final class TourneyLobby
   {
      public function TourneyLobby()
      {
      }

      public static function roomSize(room:Object) : uint
      {
         try
         {
            if(uint(room.mScreenMode) == 4 && uint(room.owner.mGameSettings.mMaxPlayers) == 2)
            {
               return 2;
            }
         }
         catch(e:Error)
         {
         }
         return 0;
      }

      public static function spread(podium:Object, slot:uint) : Boolean
      {
         try
         {
            if(slot != 1)
            {
               return false;
            }
            var room:Object = podium.owner.mCustomGameData;
            var game:Object = podium.owner.mGameSettings;
            return room != null && game != null && uint(room.mScreenMode) == 4 && uint(game.mMaxPlayers) == 2;
         }
         catch(e:Error)
         {
         }
         return false;
      }
   }
}
