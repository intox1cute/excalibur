package bh.platform
{
   public final class TrainingPlayers
   {
      public static const TRAINING:uint = 32;

      private static var lastSeen:String = "";

      public function TrainingPlayers()
      {
      }

      public static function get players() : int
      {
         var v:* = ModSettings.value("trainingPlayers");
         return v == null ? 2 : Math.max(1,Math.min(2,int(v)));
      }

      private static function joinable(party:Object) : Boolean
      {
         return players >= 2 && uint(party.mScreenMode) == TRAINING && uint(party.NumHumanPlayers()) < uint(players);
      }

      public static function join(party:Object, input:int, device:uint) : Boolean
      {
         try
         {
            if(!joinable(party) || input == 18 || input == 19)
            {
               return false;
            }
            var game:Object = party.owner;
            var profile:Object = game.mUnlockManager;
            var flag:uint = profile.mEquippedAvatar != 0 ? uint(profile.mEquippedAvatar) : uint(AvatarType.DEFAULT_AVATAR.mAvatarID);
            var slot:int = int(party.AddUserToList(game.mClientPlayerName,"",0,0,game.var_14924,party.NumHumanPlayers(),device,game.mPlatformID,
               game.var_7708,flag,profile.method_7527(),profile.var_15373));
            Platform.log("training join: device " + device + " input " + input + " -> slot " + slot + " of " +
               party.mPlayers.length);
            if(slot < 0)
            {
               return false;
            }
            if((uint(game.mGameSettings.mFlags) & 1) != 0)
            {
               party.SetTeam(slot,party.GetDefaultTeam(slot));
            }
            var select:Object = ScreenManager.screenSelectCharacter;
            select.EnableHumanMode(slot);
            select.Refresh();
            select.method_4255();
            return true;
         }
         catch(e:Error)
         {
            Platform.log("training join: " + e.message);
         }
         return false;
      }

      public static function inputType(screen:Object, device:uint) : uint
      {
         var party:Object = screen.owner.mCustomGameData;
         var type:uint = uint(party.mScreenMode);
         if(type != TRAINING || players < 2)
         {
            return type;
         }
         try
         {
            var slot:int = int(party.GetPlayerIndex(screen.owner.var_14924,device,true));
            if(slot > 0)
            {
               var member:Object = party.GetPlayerAtPlayerIndex(slot);
               if(member != null && member.IsAHuman() && member != party.var_13807)
               {
                  return 0;
               }
            }
         }
         catch(e:Error)
         {
            Platform.log("training input: " + e.message);
         }
         return type;
      }

      public static function maxPlayers(party:Object) : uint
      {
         if(players < 2 || uint(party.mScreenMode) != TRAINING)
         {
            return 0;
         }
         return uint(GameModeType.GAMEMODE_TRAINING.mMaxPlayers) + uint(players - 1);
      }

      public static function back(screen:Object, slot:uint, device:uint, member:Object) : Boolean
      {
         try
         {
            var party:Object = screen.owner.mCustomGameData;
            if(players < 2 || uint(party.mScreenMode) != TRAINING || slot == 0 || member == null || !member.IsAHuman() ||
               member.var_6725 != 0)
            {
               return false;
            }
            var podium:Object = screen.GetPodiumAtPlayerIndex(slot);
            if(podium != null && podium.mbHasCharacterMenuOpen)
            {
               return false;
            }
            party.AcceptedUserLeft(screen.owner.var_14924,device,false);
            DeviceManager.UnassignDevice(device);
            screen.UpdatePodiumHotkeys();
            Platform.log("training join: device " + device + " left, " + party.mPlayers.length + " in the party");
            return true;
         }
         catch(e:Error)
         {
            Platform.log("training back: " + e.message);
         }
         return false;
      }

      public static function applyingLook(settings:Object, player:Object) : Boolean
      {
         var game:Object = settings.owner;
         var mine:Boolean = player == game.mClientEnt;
         if(mine || players < 2 && !OnlineTraining.active || player == null || player.mBrain != null)
         {
            return mine;
         }
         try
         {
            var botChanged:Boolean = settings.var_7862 != settings.var_14948 || settings.var_15390 != settings.var_3717;
            var mineChanged:Boolean = settings.var_4174 != settings.var_1117 || settings.var_6884 != settings.var_3018 ||
               settings.var_9145 != settings.var_15184;
            return botChanged && !mineChanged;
         }
         catch(e:Error)
         {
            Platform.log("training look: " + e.message);
         }
         return mine;
      }

      public static function podiums(screen:Object) : uint
      {
         if(players < 2)
         {
            return 0;
         }
         var answer:uint = 0;
         var type:uint = 0;
         var slots:int = 0;
         try
         {
            var party:Object = screen.owner.mCustomGameData;
            type = uint(party.mScreenMode);
            slots = int(party.mPlayers.length);
            if(type == TRAINING)
            {
               answer = uint(Math.min(slots + 1,players + 1));
            }
         }
         catch(e:Error)
         {
            Platform.log("training podiums: " + e.message);
         }
         var row:String = "none";
         try
         {
            var r:Object = screen.owner.mCustomGameData.var_6590;
            row = r == null ? "none" : "min players " + r.var_136;
         }
         catch(e2:Error)
         {
         }
         var seen:String = type + "/" + slots + "/" + answer + "/" + row;
         if(seen != lastSeen)
         {
            lastSeen = seen;
            Platform.log("training podiums: lobby type " + type + ", " + slots + " slots -> " + (answer || "the game's count") +
               ", lobby row " + row);
         }
         return answer;
      }
   }
}
