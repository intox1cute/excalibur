package bh.platform
{
   import flash.utils.Dictionary;

   public final class ProfileMenu
   {
      public function ProfileMenu()
      {
      }

      public static function addEntry(menu:Object) : void
      {
         try
         {
            menu.mDropdownMenu.LoadOption(ClanData.OPTION_NAMES[12],"",menu.GetOptionCallback(12),false);
         }
         catch(e:Error)
         {
            Platform.log("profile: no View Profile entry in the player menu (" + e.message + ")");
         }
      }

      public static function friendEntry(screen:Object, friend:Object) : void
      {
         var id:uint = uint(friend.var_14924);
         var name:String = String(friend.mCharName || "");
         screen.mDropdownMenu.LoadOption(ClanData.OPTION_NAMES[12],"",function(_:Boolean):void
         {
            ProfileWindow.open(id,name);
         },false);
      }

      public static function lobbyEntry(tab:Object) : void
      {
         try
         {
            var list:Object = tab.owner.mCustomGameData.mSmartLobbyList;
            var at:uint = uint(tab.mLastOptionListDisplayIndex + HubUtil.GetFirstElementOnPage(tab.var_7383,tab.mUsersPerPage));
            if(at >= uint(list.length))
            {
               return;
            }
            var member:Object = list[at];
            var id:uint = uint(member.var_14924);
            if(id == 0)
            {
               return;
            }
            var name:String = member.var_6422 != null ? String(member.var_6422.mCharName || "") : "";
            tab.mDropdownMenu.LoadOption(ClanData.OPTION_NAMES[12],"",function(_:Boolean):void
            {
               ProfileWindow.open(id,name);
            },false);
         }
         catch(e:Error)
         {
            Platform.log("profile: no View Profile entry in the lobby menu (" + e.message + ")");
         }
      }

      private static var podiumViews:Dictionary = new Dictionary(true);

      public static function podiumEntries(board:Object) : void
      {
         try
         {
            if(board.mUserIDEntityCache == null || board.mPodiumMenus == null)
            {
               return;
            }
            for(var s:int = 0; s < int(board.mUserIDEntityCache.length); s++)
            {
               var entry:Object = board.method_162(board.mUserIDEntityCache[s]);
               var menu:Object = board.mPodiumMenus[s];
               if(entry == null || menu == null || menu.mOptionButtonCallbacks == null || uint(entry.var_14924) == 0)
               {
                  continue;
               }
               var used:int = 0;
               var have:Boolean = false;
               for(var k:int = 0; k < int(menu.mOptionButtonCallbacks.length); k++)
               {
                  if(menu.mOptionButtonCallbacks[k] != null)
                  {
                     used++;
                     have = have || menu.mOptionButtonCallbacks[k] === podiumViews[menu];
                  }
               }
               if(have || used >= int(menu.mOptionButtonCallbacks.length))
               {
                  continue;
               }
               var view:Function = podiumView(uint(entry.var_14924),entry.var_6422 != null ?
                  String(entry.var_6422.mCharName || "") : "");
               podiumViews[menu] = view;
               menu.LoadOption(ClanData.OPTION_NAMES[12],"a_PodiumMenuIcon_Friends","UI_Icons",used,view);
               menu.method_8406();
            }
         }
         catch(e:Error)
         {
            Platform.log("profile: no View Profile entry in the podium menus (" + e.message + ")");
         }
      }

      public static function menuLabels(screen:Object) : String
      {
         try
         {
            return screen.mDropdownMenu.mOptionNames.join(" | ");
         }
         catch(e:Error)
         {
            return "unreadable (" + e.message + ")";
         }
         return "";
      }

      private static function podiumView(id:uint, name:String) : Function
      {
         return function(... _):void
         {
            ProfileWindow.open(id,name);
         };
      }

      public static function view(menu:Object) : void
      {
         try
         {
            var who:Object = menu.method_3313();
            if(who != null && uint(who.var_14924) != 0)
            {
               ProfileWindow.open(uint(who.var_14924));
            }
         }
         catch(e:Error)
         {
            Platform.log("profile: View Profile failed (" + e.message + ")");
         }
      }
   }
}
