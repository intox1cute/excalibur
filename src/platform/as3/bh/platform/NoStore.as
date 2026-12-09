package bh.platform
{
   public final class NoStore
   {
      private static var watching:Boolean = false;

      public static function init() : void
      {
         if(watching)
         {
            return;
         }
         watching = true;
         Hooks.frameRendering.add(function():void
         {
            try
            {
               var page:Object = ScreenManager.screenRewards;
               if(page == null || !page.isActive)
               {
                  return;
               }
               if(page.mGoldGroup != null && page.mGoldGroup.clip.visible)
               {
                  page.mGoldGroup.clip.visible = false;
               }
               if(page.var_7404 != null && page.var_7404.clip.visible)
               {
                  page.var_7404.clip.visible = false;
               }
            }
            catch(e:Error)
            {
            }
         });
      }

      public static function storeCreated(screen:Object) : void
      {
         try
         {
            if(screen.mBuyIdolsButton != null)
            {
               screen.mBuyIdolsButton.clip.visible = false;
            }
         }
         catch(e:Error)
         {
            Platform.log("nostore: " + e.message);
         }
      }

      public static function storeHighlight(screen:Object, target:Object) : Boolean
      {
         return target == class_500.BUY_BUTTON;
      }

      public static function buyCoins(game:Object) : Boolean
      {
         Platform.log("nostore: the buy-coins popup is not opened (no store)");
         return true;
      }
   }
}
