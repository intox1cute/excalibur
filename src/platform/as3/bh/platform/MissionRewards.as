package bh.platform
{
   public final class MissionRewards
   {
      public function MissionRewards()
      {
      }

      public static function init() : void
      {
         Hooks.frameStarting.add(clearGold);
         Hooks.frameRendering.add(hideHubCoins);
      }

      private static function hideHubCoins() : void
      {
         try
         {
            var hub:Object = ScreenManager.hubScreenNotifications;
            if(hub == null || !hub.isActive || hub.mRows == null)
            {
               return;
            }
            for each(var row:Object in hub.mRows)
            {
               var d:Object = row.mData;
               if(d != null && d.var_12666 != 0 && d.var_11272 == 0 && row.var_5790 != null)
               {
                  row.var_5790.method_403(false);
                  row.var_11272.method_403(false);
               }
            }
         }
         catch(e:Error)
         {
         }
      }

      private static function clearGold() : void
      {
         var table:Object = MissionType.gMissionTypesByID;
         if(table == null || table.h == null)
         {
            return;
         }
         var n:int = 0;
         for each(var m:Object in table.h)
         {
            n++;
            if(m != null)
            {
               m.mRewardGold = 0;
            }
         }
         if(n == 0)
         {
            return;
         }
         Hooks.frameStarting.remove(clearGold);
         Platform.log("missions: gold rewards cleared on " + n + " missions");
      }
   }
}
