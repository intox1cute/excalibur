package bh.platform
{
   import flash.display.DisplayObject;
   import flash.utils.getTimer;

   public final class PassMatchStars
   {
      private static const SETTLE_MS:int = 700;
      private static const GIVE_UP_MS:int = 15000;

      private static var shownAt:int = -1;
      private static var quietSince:int = -1;
      private static var done:Boolean = false;

      public function PassMatchStars()
      {
      }

      public static function init() : void
      {
         Hooks.frameRendering.add(tick);
      }

      private static function tick() : void
      {
         try
         {
            var page:Object = ScreenManager.var_12350;
            if(page == null || !page.isActive || !class_405.var_9134)
            {
               shownAt = -1;
               done = false;
               return;
            }
            var now:int = getTimer();
            if(shownAt < 0)
            {
               shownAt = now;
               quietSince = -1;
            }
            if(done)
            {
               return;
            }
            if(!quiet(page) && now - shownAt < GIVE_UP_MS || popup())
            {
               quietSince = -1;
               return;
            }
            if(quietSince < 0)
            {
               quietSince = now;
            }
            if(now - quietSince < SETTLE_MS)
            {
               return;
            }
            done = true;
            fly();
         }
         catch(e:Error)
         {
            done = true;
            Platform.log("pass match stars: " + e);
         }
      }

      private static function popup() : Boolean
      {
         return ScreenManager.var_8535 != null && ScreenManager.var_8535.isActive ||
                ScreenManager.var_650 != null && ScreenManager.var_650.isActive;
      }

      private static function quiet(page:Object) : Boolean
      {
         if(class_410.IsAnimating())
         {
            return false;
         }
         for each(var list:Object in [page.var_2991,page.var_10795,page.var_1092])
         {
            if(list == null || list.var_14480 == null)
            {
               continue;
            }
            for each(var row:Object in list.var_14480)
            {
               if(row != null && row.var_11767 && row.var_6843 < 1)
               {
                  return false;
               }
            }
         }
         return true;
      }

      private static function fly() : void
      {
         var c:Object = ScreenManager.owner.var_12248;
         var bar:Object = ScreenManager.var_9129;
         if(c == null || bar == null || class_387.var_13480)
         {
            return;
         }
         var gained:int = int(c.var_10665) - int(c.var_14214);
         var n:int = gained - int(class_387.var_14436);
         if(n <= 0)
         {
            return;
         }
         var from:DisplayObject = bar.var_2330 as DisplayObject;
         if(from == null || from.stage == null)
         {
            from = bar.mWindow != null ? bar.mWindow.clip as DisplayObject : null;
         }
         if(from == null)
         {
            return;
         }
         var path:uint = c.var_7184;
         var tier:uint = c.method_716(path);
         var max:uint = class_23.method_9030(path,c.var_6920);
         if(path == c.var_5786 && tier == max)
         {
            return;
         }
         var star:uint = c.var_14214 % 12;
         var pos:uint = star + tier * 12;
         var end:uint = max * 12;
         if(end < pos)
         {
            return;
         }
         class_389.var_11935 = 0;
         var skip:uint = class_387.var_14436;
         while(skip > 0)
         {
            if(pos + skip < end)
            {
               pos += skip;
               tier = uint(int(pos / 12));
               star = pos % 12;
               break;
            }
            if(path == c.var_5786)
            {
               return;
            }
            skip -= end - pos;
            var next:uint = nextPath(c,path);
            if(next == path)
            {
               return;
            }
            path = next;
            tier = c.method_716(path);
            max = class_23.method_9030(path,c.var_6920);
            star = 0;
            pos = tier * 12;
            end = max * 12;
         }
         if(tier == max)
         {
            return;
         }
         Platform.log("pass match stars: " + n + " (gained " + gained + ", " + class_387.var_14436 + " from quests)");
         for(var i:int = 0; i < n; i++)
         {
            var last:Boolean = false;
            star++;
            if(star >= 12)
            {
               tier++;
               star = 0;
               if(tier >= max)
               {
                  if(path == c.var_5786)
                  {
                     star = 12;
                     last = true;
                  }
                  else
                  {
                     next = nextPath(c,path);
                     if(next == path)
                     {
                        return;
                     }
                     path = next;
                     tier = c.method_716(path);
                     max = class_23.method_9030(path,c.var_6920);
                  }
               }
            }
            bar.method_8141(from,340 + Math.random() * 80,-320 + Math.random() * 80,1.32,0.54,800,star,path,tier);
            ++class_387.var_14436;
            if(last)
            {
               return;
            }
         }
      }

      private static function nextPath(c:Object, full:uint) : uint
      {
         class_389.var_11935 |= 1 << full;
         var last:uint = uint(class_23.var_8548.method_5042(c.var_6920));
         if(c.var_5786 < last)
         {
            return c.var_5786;
         }
         for(var p:int = 0; p < last + 1; p++)
         {
            if(uint(p) != full && (class_389.var_11935 & 1 << p) == 0 && c.method_716(p) < class_23.method_9030(p,c.var_6920))
            {
               return p;
            }
         }
         return full;
      }
   }
}
