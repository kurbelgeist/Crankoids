-- lua tests/test_smoke.lua (from the project root)
local H = dofile("tests/stub.lua")
math.randomseed(3)
H.load("main", [[

X = { state = function() return gameState end, rocks = function() return #asteroids end, wave = function() return wave end,
	clear = function() asteroids = {} end, lives = function(n) lives = n end,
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
