-- lua tests/test_smoke.lua (from the project root)
local H = dofile("tests/stub.lua")
math.randomseed(3)
H.load("main", [[

X = { state = function() return gameState end, rocks = function() return #asteroids end, wave = function() return wave end,
	clear = function() asteroids = {} end, setWave = function(n) wave = n end,
	fastest = function() local m = 0 for _, a in ipairs(asteroids) do m = math.max(m, math.abs(a.velocity.x), math.abs(a.velocity.y)) end return m end, lives = function(n) lives = n end,
	safe = function() ship.invulnerableFrames = 100 end, hit = function() ship.invulnerableFrames = 0 asteroids = { Asteroid(ship.x, ship.y, 3) } end }]])
local ok = H.ok
H.frame("A")
ok(X.state() == "playing", "A starts")
H.frame()
ok(H.shows("Wave 1"), "the wave is announced")
local counts = {}
for w = 1, 9 do
	counts[w] = X.rocks()
	X.clear(); X.safe(); H.frame()
end
ok(table.concat(counts, " ") == "4 5 6 7 8 9 10 10 10", "rocks per wave: " .. table.concat(counts, " "))
ok(rockSpeedScale(1) == 1 and rockSpeedScale(7) == 1, "rocks keep their speed up to wave 7")
ok(rockSpeedScale(8) > 1 and rockSpeedScale(12) > rockSpeedScale(8), "from wave 8 they get faster a wave")
ok(rockSpeedScale(17) == 1.5 and rockSpeedScale(500) == 1.5, "and stop at half as fast again")
do
	local at = X.wave()
	local slow, fast = 0, 0
	for _ = 1, 40 do
		X.setWave(6); X.clear(); X.safe(); H.frame()
		slow = math.max(slow, X.fastest())
		X.setWave(39); X.clear(); X.safe(); H.frame()
		fast = math.max(fast, X.fastest())
	end
	ok(slow <= 1 and fast > 1 and fast <= 1.5, "wave 7 rocks stay under 1 px a frame, wave 40 rocks under 1.5: " .. slow .. " " .. fast)
	X.setWave(at)
end
local before = H.notes
H.frame("B")
ok(H.notes > before, "a shot makes a sound")
X.lives(1); X.hit(); H.frame()
ok(X.state() == "gameOver", "the last ship ends the game")
for _ = 1, 30 do H.frame("A") end
ok(X.state() == "gameOver", "tapping thrust does not skip the result")
for _ = 1, 12 do H.frame() end
H.frame("A")
ok(X.state() == "start", "A leads on after a moment")
H.fuzz(60000)
ok(true, "random input")
H.done()
