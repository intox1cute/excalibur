package bh.platform
{
   public final class Ranks
   {
      public static const VALHALLAN_AT:uint = 3000;

      public function Ranks()
      {
      }

      public static function steps() : Vector.<uint>
      {
         var v:Vector.<uint> = Vector.<uint>([0,1,0,100,200,300,400]);
         for(var t:int = 1; t < 6; t++)
         {
            v.push(500 * t - 100);
            for(var k:int = 0; k < 5; k++)
            {
               v.push(500 * t + 100 * k);
            }
         }
         return v;
      }

      public static const RANKED_MODES:Array = ["1v1StockRanked","TeamStockRanked"];

      public static function init() : void
      {
         try
         {
            RatingInfo.STAR_RANKING = steps();
            RatingInfo.STAR_RANKING_LENGTH = int(RatingInfo.STAR_RANKING.length);
         }
         catch(e:Error)
         {
            Platform.log("ranks: could not set the rank steps (" + e.message + ")");
         }
         Hooks.frameStarting.add(applyRankedRules);
      }

      private static function applyRankedRules() : void
      {
         if(GameModeType.sGameModeDict == null || GameModeType.GetGameModeByName(RANKED_MODES[0]) == null)
         {
            return;
         }
         Hooks.frameStarting.remove(applyRankedRules);
         rankedRules();
         Hooks.frameStarting.add(warmUpRules);
      }

      private static var warmUp:Object = null;
      private static var warmUpItems:Object = null;
      private static var warmUpRanked:Boolean = false;

      private static function warmUpRules() : void
      {
         try
         {
            if(warmUp == null)
            {
               warmUp = GameModeType.GetGameModeByName("TrainingModeQueue");
               if(warmUp == null)
               {
                  Hooks.frameStarting.remove(warmUpRules);
                  return;
               }
               warmUpItems = warmUp.var_144;
            }
            var core:Object = ScreenManager.owner;
            var pl:Object = core != null && core.mCustomGameData != null ? core.mCustomGameData.var_2432 : null;
            var ranked:Boolean = pl != null && pl.mbRanked;
            if(ranked != warmUpRanked)
            {
               warmUpRanked = ranked;
               warmUp.var_144 = ranked ? "StandardNoGadgets" : warmUpItems;
               Platform.log("ranks: the queue's warm-up plays with " + warmUp.var_144 + (ranked ? " (ranked queue)" : ""));
            }
         }
         catch(e:Error)
         {
         }
      }

      private static function rankedRules() : void
      {
         for each(var name:String in RANKED_MODES)
         {
            try
            {
               var row:Object = GameModeType.GetGameModeByName(name);
               if(row == null)
               {
                  continue;
               }
               if(row.var_10001)
               {
                  row.mLevelSetName = row.var_10001;
               }
               row.var_144 = "StandardNoGadgets";
               Platform.log("ranks: " + name + " plays " + row.mLevelSetName + " with " + row.var_144);
            }
            catch(e:Error)
            {
               Platform.log("ranks: " + name + ": " + e.message);
            }
         }
      }

      public static function tierNumber(rating:int) : int
      {
         if(rating < 0 || rating >= int(VALHALLAN_AT))
         {
            return 0;
         }
         var stars:uint = RatingInfo.CalculateStarRating(uint(Math.max(1,rating)));
         return stars == 0 ? 0 : 6 - int(RatingInfo.GetNotchFromIndex(stars));
      }
   }
}
