extends RefCounted
## All gameplay feel numbers. Units: yards, seconds.

const MERCY_MARGIN := 28    # lead required to end a match with the private-host setting
const NEXT_PLAY_DELAY := 2.0   # s from the whistle to the next down's lineup (main.gd; Enter skips the wait)
# Hurry-up (#152): a private Classic host preset. After an ordinary in-bounds dead ball (Match.hurry_up_next)
const HURRY_UP_NEXT_PLAY_DELAY := 1.0   # s from the whistle to the lineup
const HURRY_UP_PLAY_CLOCK := 12.0       # s on the play clock for that down

# Movement
const RUN_SPEED := 7.0
const SPRINT_SPEED := 9.5
const DECEL := 24.0          # slide deceleration after a tackle dive
const BLOCK_SPEED := 2.8
const DASH_SPEED := 13.0
const SPIN_SPEED := 7.5
const DASH_TIME := 0.22
const SPIN_TIME := 0.32
const MOVE_CHARGE_PER_YARD := 0.05
# Jump (#379): Space / A in live play. A committed hop: takeoff velocity, no steering.
const JUMP_TIME := 0.6             # s in the air
const JUMP_HEIGHT := 0.9           # yd, feet at the peak (mid-air)
const JUMP_STAMINA := 0.05         # stamina per jump
const JUMP_CHAIN_STAMINA := 0.25   # instead, for a jump within JUMP_CHAIN_WINDOW of the last landing
const JUMP_CHAIN_WINDOW := 0.5     # s after landing
const QB_DROPBACK_SLOW_START := 14.0  # yards behind the line of scrimmage
const QB_DROPBACK_SLOW_END := 20.0
const QB_DROPBACK_SPEED_FLOOR := 0.65

# Stamina (0..1)
const STAMINA_DRAIN := 0.25  # per second while sprinting
const STAMINA_REGEN := 0.15  # per second while not sprinting
const STAMINA_LOCKOUT_RECOVER := 0.25

# Field (regulation)
const FIELD_LENGTH := 100.0
const FIELD_WIDTH := 53.33
const ENDZONE_DEPTH := 10.0
const OOB_MARGIN := 2.0

# Ball
const SNAP_TIME := 0.35        # seconds for snap flight C -> QB
const BALL_CARRY_HEIGHT := 1.1 # yards above turf when held

# Run game
const HANDOFF_REACH := 1.6
const HANDOFF_COOLDOWN := 0.8
const AI_HANDOFF_WINDOW := 1.5
const PITCH_REACH := 10.0       # how far the QB can toss it back to a runner (#555: a back running away still gets it)
const PITCH_TIME := 0.3         # seconds the pitch is in the air (it flies like the snap)
const PITCH_TRAIL := 1.5        # a bot pitch man stays this far behind the QB's depth until the toss (#555)
const OPTION_WIDTH := 4.0       # a bot QB on an option runs the pitch man's path this far inside it (#555)
const AI_OPTION_READ := 3.5     # a bot QB on an option pitches when a free defender gets this close (#555)
const MESH_SIDE := 0.9          # a handoff called to a side: the carrier meets the QB this far to it (#555)
const MOTION_SPEED := 6.0       # yd/s a player in pre-snap motion jogs his drawn path (#555)
const MOTION_DEPTH := 2.5       # yd off the ball the QB's man in motion jogs (#348): behind the line (1), in front of the QB (5)
const MOTION_OUT := 6.0         # yd a man the QB motions from near the ball goes to the outside (#348)
const HUDDLE_DEPTH := 7.0       # the offense huddles this far behind the ball (src/sim/huddle.gd)
const HUDDLE_JOG_SPEED := 8.0   # yd/s breaking the huddle to the line (a 7v7 wideout: ~2.4 s)
const HUDDLE_BREAK_MAX := 5.0   # s: anyone not set by then (bodies in the way) is placed on his spot
const AI_HUDDLE_TIME := 1.2     # a bot offense huddles this long before it calls the play
const DEF_HUDDLE_TIME := 6.0    # s a defense may keep its huddle once the offense breaks (#542), then it breaks on its call
const RUN_BLOCK_LANE_WEIGHT := 0.55

# Passing
const GRAVITY := 10.73          # yd/s^2
const RELEASE_HEIGHT := 2.0
const CATCH_HEIGHT := 1.1
const THROW_SPEED_MIN := 12.0
const THROW_SPEED_MAX := 30.0
const THROW_INHERIT := 0.3      # fraction of thrower velocity added to ball
const PLAYER_PASS_POWER := 0.68
const THROW_CHARGE_TIME := 0.9  # POV passer: seconds of hold to full power (distance)
const THROW_CLOCK := 6.0        # 3v3 (no pass rush): a QB still holding it behind the line this long is sacked (#956)
const THROW_CLOCK_RUSH := 12.0  # 5v5/7v7: the rush sacks or hurries a bot QB long before; this ends a no-rush down (#963)

# Offensive alignment, as fractions of the field width.
const TWINS_RIGHT_INNER_X := 0.68
const TWINS_RIGHT_OUTER_X := 0.84

# Catching
const CATCH_RADIUS := 1.2
const CATCH_REACH_BONUS := 0.5      # extra yards with the reach control held
const CATCH_REACH_SPEED_SCALE := 0.8
const CATCH_MIN_HEIGHT := 0.3
const CATCH_MAX_HEIGHT := 2.6
const CONTEST_MARGIN := 0.35
const MIN_PASS_TRAVEL := 2.5      # ball must travel this far before it can be caught/deflected
const BATTED_PASS_MAX_TRAVEL := 5.0   # short defensive contact ends the pass incomplete
const INT_RADIUS := 0.6           # defender must be this close to the ball to intercept
const GROUNDING_PRESSURE_RADIUS := 2.5
const GROUNDING_RECEIVER_RADIUS := 5.0

# Tackling
const DIVE_SPEED := 11.0
const DIVE_TIME := 0.35
const TACKLE_REACH := 1.0
const DIVE_RECOVER := 1.0
# Forward progress (C06a, #98): a tackle is spotted where the carrier's progress was stopped
const CONTACT_REACH := 1.0            # an opponent this close is "in contact" with the carrier
const FORWARD_PROGRESS_GRACE := 0.3   # s the contact window stays open after contact breaks
const FORWARD_PROGRESS_BANNER := 0.5  # yd credited back before the HUD calls it out
# Stumble (#389): running into a diving or grounded opponent costs speed for a moment.
# severity = runner speed / SPRINT_SPEED * square * balance; docs/features/movement.md "Stumbles".
const TRIP_MIN_SPEED := 4.0       # yd/s: slower runners (and engaged blockers) never trip
const ANKLE_REACH := 1.35         # a diving opponent between TACKLE_REACH and this clips the carrier
const TRIP_REACH := 0.75          # BODY_RADIUS + 0.3: running through a body on the turf
const TRIP_SQUARE_ALONG := 0.6    # square factor running along a body; 1.0 crossing it square-on
const ANKLE_SQUARE := 0.6         # an ankle tap is glancing by definition
const TRIP_BALANCE_TIRED := 1.15  # balance factor at 0 stamina...
const TRIP_BALANCE_FRESH := 0.9   # ...and at full stamina
const BOBBLE_SEVERITY := 0.25     # tiers: below this nothing happens
const STUMBLE_SEVERITY := 0.6     # 1.0+ is a TRIP (falls, #391); until then it is a STUMBLE
const BOBBLE_FLOOR := 0.75        # speed multiplier at the start of a bobble...
const BOBBLE_TIME := 0.25         # ...easing back to 1 over this many s
const STUMBLE_FLOOR := 0.45
const STUMBLE_TIME := 0.6         # no sprint for the whole stumble
const STUMBLE_LOCK := 0.2         # s after a STUMBLE starts with no spin/dash/dive/jump
const TRIP_IMMUNE := 0.5          # s after a trip with no new one: one pile, one stumble
# Press / jam (#35, src/sim/press.gd; docs/features/defense.md "Press and jam"). A landed jam is a STUMBLE.
const JAM_WINDUP := 0.25          # s from the Grab press to the hit; the receiver's dash or spin in this beats it
const JAM_REACH := 1.4            # yd: the nearest receiver this close when the windup ends takes the jam
const JAM_DEPTH := 5.0            # yd past the LOS: deeper receivers can't be jammed (the 5-yard contact zone)
const JAM_KNOCK := 0.4            # a jammed receiver's velocity is cut to this fraction on the hit
const JAM_BOT_REACT := 0.1        # s into a windup before a bot receiver can answer it
const JAM_ENGAGE := 4.0           # yd: a bot defender takes on a receiver this close to jam him...
const JAM_BOT_WINDOW := 1.0       # ...in this many s after the snap (bots wait for the snap's catch), then plays his assignment
const JAM_BOT_LEAD := 0.6         # yd past JAM_REACH at which a bot defender presses: the windup closes it

# Q / E spin: the evade spin (SPIN_TIME/SPIN_SPEED above) angled this far off facing
const SPIN_ANGLE := 35.0        # degrees

# POV passing: the QB's view pitch sets the launch angle
const POV_ANGLE_MIN := -10.0    # degrees
const POV_ANGLE_MAX := 70.0

# Placeholder AI
const AI_RUSH_DELAY := 2.5
const AI_DIVE_RANGE := 2.0

# Bodies + blocking
const BODY_RADIUS := 0.45
const ENGAGE_DIST := 1.0
const ENGAGE_FACING_DOT := 0.3
## A defender moving faster than ENGAGE_FOE_MOVING (yd/s) is blocked only when his heading . the
## direction to the blocker reaches ENGAGE_FOE_HEADING_DOT (the blocker is ahead of his path, about
## 78 deg either side): no blocks from behind or on a pair running side by side the same way.
const ENGAGE_FOE_MOVING := 1.0
const ENGAGE_FOE_HEADING_DOT := 0.2
const BLOCK_DRIVE := 0.7       # fraction of defender displacement taken from blocker
const BLOCK_IMMUNITY := 0.75
const BLOCKER_BEATEN := 1.5   # after a shed, the blocker cannot re-engage for this long
const BLOCKING_POCKET_TIME := [3.0, 2.5, 2.5]   # clean-pocket seconds per training level (#534)
# Line Play 2.0 contact read (#518, docs/design/line-play-v2.md): src/sim/line_play.gd
const READ_SIDE_DEADZONE := 0.35   # move dir across the blocker->rusher axis below this reads MIDDLE
const READ_WIN_LEVERAGE := 0.4     # a blocker who wins the read grabs with the leverage bar this far his way
const FLIP_DOWN := 1.5             # s down: a jumping rusher caught by a MID grab
const CHOP_DOWN := 1.0             # s down: a MID rusher chopped by a LOW blocker
const CHOP_MISS_DOWN := 0.75       # s down: a LOW blocker hurdled by a HIGH rusher
const SHED_BURST := 1.25           # speed multiplier for a rusher who beats a block (slip, hurdle, shed)
const SHED_BURST_TIME := 0.5       # s of SHED_BURST
# Leverage bar (#519): the rusher jukes, the blocker mirrors. -1 = shed, +1 = pancake.
const JUKE_MIN := 0.6              # stick across the blocker axis at least this far counts as a side
const MIRROR_WINDOW := 0.2         # s the blocker has to match a juke (tune for ~100 ms RTT)
const MIRROR_GAIN := 0.25          # leverage toward the blocker for a mirrored juke
const JUKE_GAIN := 0.3             # leverage toward the rusher for a juke the window let through
const AI_MIRROR_DELAYS := [0.18, 0.12, 0.08]   # Easy, Normal, Hard reaction seconds (#838)
const AI_MIRROR_MISS := [40, 25, 10]           # Easy, Normal, Hard miss percentage per juke (#838)
const AI_JUKE_EVERY := 0.3                     # s between an engaged bot rusher's juke beats (#839, src/sim/ai_line_jukes.gd)
const AI_JUKE_RATE := [35, 55, 75]             # Easy, Normal, Hard percentage of beats he commits to a juke (#839)
# Bot opening reads (#840, src/sim/ai_line_reads.gd): integer weights of a hashed draw at contact.
const AI_READ_NATURAL_W := 12    # his natural read (what his input gives: MID, the side he moves to)
const AI_READ_MEMORY := 4       # reads kept per athlete (`read_hist`): the longest memory a level weighs
const AI_READ_MEMORIES := [2, 4, 4]    # Easy, Normal, Hard: how many of the opponent's last reads a bot weighs (#902)
const AI_READ_COUNTER_W := 1    # weight each remembered read adds to every option that beats it
const AI_READ_LEANS := [0, 0, 12]   # Easy, Normal, Hard: weight a habit (a LOW, HIGH or side in more than half the memory) adds to its counters (#952)
const PANCAKE_DOWN_MIN := 0.75     # s down for a pancake that took the whole hold to fill
const PANCAKE_DOWN_MAX := 2.25     # s down for one filled in PANCAKE_FAST_FILL or less
const PANCAKE_FAST_FILL := 0.5     # s engaged: a pancake this fast gets the full PANCAKE_DOWN_MAX
# Run / pass block modes (#520) from the play call: DRIVE on runs, ANCHOR on everything else.
const DRIVE_HOLD := 1.2            # s a run block lasts before the neutral release
const DRIVE_BLOCK_DRIVE := 0.8     # run block: fraction of the rusher's displacement taken from the blocker
const DRIVE_PUSH := 0.6            # yd/s a run-blocked pair slides toward the rusher (he's driven back)
const DRIVE_BAR_BIAS := 0.15       # leverage per second toward the pancake on a run block
const ANCHOR_HOLD := 1.8           # s a pass block lasts (BLOCK_DRIVE applies)
const ANCHOR_GIVE := 0.3           # yd/s a pass-blocked pair slides toward the blocker (he gives ground to a rusher pushing in)

# Blocking zone (#253): offensive C/OL may not be more than this far past the LOS when a pass is thrown
const BLOCK_ZONE_DEPTH := 5.0            # yd past the LOS; exactly 5 is legal
const BLOCK_ZONE_PENALTY_YARDS := 10.0    # illegal man downfield: yards from the previous spot, down replayed
const AI_BLOCK_ZONE_MARGIN := 1.0        # bot linemen stop this far inside the zone (collisions nudge them)

# AI QB
const AI_QB_THROW_TIME := 2.0
const AI_QB_COVER_2_CROSSING_ADVANCE := 1.15   # 3v3 Mesh and Slants before the crossing window closes
const AI_QB_SLANTS_COVER_2_ADVANCE := 0.75  # s: 5v5 quick game before the underneath zone closes
const AI_QB_PASS_POWER := 0.65
const AI_QB_MESH_COVER_1_POWER := 0.95   # 3v3 Normal: quick ball to a Mesh receiver before the man closes
const AI_QB_SLANTS_COVER_1_DELAY := 1.0  # s: 3v3 Normal: let the slant clear man coverage if the pocket holds
const AI_QB_DEPTH_WEIGHT := 0.2
const AI_QB_PRESSURE := 3.0

# Fumbles / loose ball
const FUMBLE_BEHIND_DOT := 0.5      # diver.facing . carrier.facing above this counts as "from behind"
const FUMBLE_HIT_RISK := 0.08       # strip chance of a full-force hit (closing speed DIVE+SPRINT) on a fresh carrier
const FUMBLE_REAR := 0.25           # extra chance for a jogging carrier hit squarely from behind
const FUMBLE_REAR_SPRINT := 0.97    # ...and for a sprinting one (readable: don't sprint with a defender on your back)
const FUMBLE_FRESH_STAMINA := 0.84  # fatigue starts below this stamina
const FUMBLE_FATIGUE_GAIN := 6.0    # exhausted carrier: chance x(1 + gain)
const FUMBLE_MAX_RISK := 0.97
const FUMBLE_KNOCKDOWN := 0.8
const LOOSE_FRICTION := 6.0       # yd/s^2 rolling deceleration
const LOOSE_BOUNCE := 0.35        # vertical restitution
const RECOVER_RADIUS := 0.8
const RECOVER_MAX_HEIGHT := 1.0

# Bots
const NEUTRAL_ZONE_HALF := 0.5     # pre-snap: each side stops this far from the LOS
const STANCE_DOUBLE_TAP := 0.35    # s: a set defender's two Space presses within this break stance (#142)
const BARRIER_HEIGHT := 2.4        # LOS barrier wall height (m)
const BARRIER_REVEAL_DIST := 3.0   # barrier brightens near athletes within this (yd)
const BARRIER_DROP_TIME := 0.3     # barrier dissolve after the snap (s)
const AI_SNAP_DELAY := 2.5         # AI-only offense snaps after this long presnap
const AI_COVER_REACTION := 0.25   # defender reacts to where the receiver was
const AI_COVER_TRAIL := 0.8       # yards behind along the receiver's path
const AI_SPY_DEPTH := 6.0
const AI_DEEP_ZONE := 14.0
const AI_PROTECT_BALL_RANGE := 4.0 # don't sprint with a defender this close
const AI_SPY_BLITZ_TIME := 3.5     # QB still holding it: the spy attacks
const AI_QB_DEEP_READ_ADVANCE := 0.2  # read larger Classic Deep Shot before coverage settles
const AI_QB_DEEP_COVER_1_ADVANCE := 0.75  # s: 7v7 Deep Shot v Cover 1 reads before the man defender recovers (#756, all levels #785)
const AI_QB_LANE_FRACTION := 0.67     # early flight, before the receiver contest
const AI_QB_SLANTS_COVER_3_ADVANCE := 0.75  # s: release before the underneath zones close in 5v5 and 7v7
const AI_QB_SLANTS_COVER_3_POWER := 0.95    # fast pass across the larger Classic fields
const AI_QB_CURLS_COVER_2_READS := [0.0, 0.0, 1.25]   # Easy, Normal, Hard s: 7v7 Curls v Cover 2 read before the flat defender sits under the curl (#951)
const AI_QB_MIN_SEPARATION := 1.5
const AI_QB_MAX_HOLD := 3.2
const AI_QB_JAM_DELAY := 0.3   # s past the read the bot QB lets a receiver jammed this play run (#803)

# Chaosball
const CHAOS_GRAVITY_SCALE := 0.45
const CHAOS_MAX_BOUNCES := 3
const BOUNCE_RESTITUTION := 0.55
const BOUNCE_FRICTION := 0.8
const AI_CHAOS_PRESSURE := 3.5
const LOB_ANGLE := 65.0           # degrees, touch-pass arc
const PASS_CLOCK := 5.0              # Chaosball: ball explodes if held this long
const STREAK_BASE_POINTS := 2
const STREAK_MAX_POINTS := 7
const AI_PASS_CLOCK_MARGIN := 1.2

# Defensive play suggestions
const DEFENSE_GOAL_LINE_RANGE := 5.0
const DEFENSE_PREVENT_DISTANCE := 15.0
const DEFENSE_PREVENT_TIME := 60.0
const DEFENSE_UNDER_DEPTH := 8.0
const DEFENSE_DEEP_DEPTH := 18.0
const DEFENSE_PREVENT_DEPTH := 25.0
const DEFENSE_GOAL_DEPTH := 4.0
const HUDDLE_SECONDS := 5.0
const PROTECTION_RANGE := 8.0

# Kicking (B09/C02). Kicks are deterministic: aim + power meter, no random wobble.
const KICK_SPEED_MIN := 14.0       # yd/s at 0 power
const KICK_SPEED_MAX := 27.0       # yd/s at full power (~66 yd carry)
const KICK_HEIGHT := 0.3           # ball height at contact
const KICK_ANGLE := {"punt": 52.0, "fg": 38.0, "kickoff": 42.0}   # degrees
const KICK_BLOCK_WINDOW := 5.0     # ball travel (yd) during which rushers can block it
const KICK_BLOCK_HEIGHT := 3.0
const KICK_BLOCK_REACH := 1.0
const KICK_REST_TIME := 1.5        # an unfielded kick that stops rolling is downed
const ONSIDE_MIN_TRAVEL := 10.0    # kicking team may recover a kickoff past this
const CROSSBAR_HEIGHT := 3.3
const UPRIGHT_SPAN_FRACTION := 0.116   # of field width, clamped 4.5..6.2 (matches field art)
const PUNT_DEPTH := 10.0           # punter's depth behind the LOS
const FG_HOLD_DEPTH := 7.0         # holder's depth behind the LOS
const KICKOFF_RETURNER_DEPTH := 0.1    # returner stands at this fraction of the field from his goal
const PUNT_RETURNER_DEPTH := 38.0  # yd past the LOS
const KICKOFF_DEFAULT_POWER := 0.85    # Space / play clock kickoff
const AI_FG_MAX := 50.0            # longest field goal (kick distance) a bot tries
const AI_GO_FOR_IT := 2.0          # bots go for it on 4th & this or less past midfield
const AI_FAIR_CATCH_PRESSURE := 5.0    # bot returner fair-catches when coverage is this close to the landing spot (#189)
# #914 bot kick blocks (ai_kick_rush.gd). Numbers and the sweep: docs/features/kicking.md "Design decisions".
const AI_KICK_BLOCK := [0.01, 0.02, 0.03]   # Easy, Normal, Hard: share of punts / FGs a bot defense goes for the block
const AI_KICK_BLOCK_AHEAD := 1.5         # yd in front of the kicker: the spot a block rusher runs and dives at
const AI_KICK_DIVE_RANGE := 3.5          # yd from that spot: he dives (a dive covers DIVE_SPEED * DIVE_TIME = 3.85)
const AI_KICK_HOLD := {"punt": 0.35, "fg": 0.15}   # s a bot kicker holds the snap before he kicks (punter's steps)
