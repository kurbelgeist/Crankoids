import "CoreLibs/graphics"
import "CoreLibs/object"
import "CoreLibs/sprites"

local gfx = playdate.graphics
local snd = playdate.sound

playdate.display.setRefreshRate(50)

local SCREEN_WIDTH = 400
local SCREEN_HEIGHT = 240

local ship = nil
local asteroids = {}
local bullets = {}
local score = 0
local lives = 3
local highScore = 0
local newHighScore = false
local gameState = "start"
local gameOverFrames = 0      -- A is thrust too: game over ignores it for a moment
local wave = 1
local waveCardFrames = 0
local WAVE_CARD_FRAMES = 70

-- One synth per sound, so a shot never cuts off a blast.
local sfx = {}
do
    local function voice(wave_type, decay, volume)
        local s = snd.synth.new(wave_type)
        s:setADSR(0, decay, 0, 0.05)
        s:setVolume(volume)
        return s
    end
    sfx.shot = voice(snd.kWaveSquare, 0.07, 0.18)
    sfx.blast = voice(snd.kWaveNoise, 0.25, 0.5)
    sfx.thrust = voice(snd.kWaveNoise, 0.08, 0.15)
    sfx.death = voice(snd.kWaveSawtooth, 0.6, 0.45)
    sfx.wave = voice(snd.kWaveTriangle, 0.25, 0.45)
end

local titleFont = nil
local gameFont = nil

local waitForARelease = false

-- Title/game-over screen decorative state
local titleStars = {}
local titleAsteroids = {}
local titleBlinkTimer = 0
local titleBlinkVisible = true

class('Ship').extends()

-- After losing a life the ship is untouchable for ~2 s (50 fps) and blinks.
local RESPAWN_INVULNERABLE_FRAMES = 100
local INVULNERABLE_BLINK_FRAMES = 5

function Ship:init(x, y)
    Ship.super.init(self)
    self.x = x or SCREEN_WIDTH / 2
    self.y = y or SCREEN_HEIGHT / 2
    self.angle = 0
    self.velocity = {x = 0, y = 0}
    self.radius = 8
    self.thrust = false
    self.thrustPower = 0.3
    self.friction = 0.98
    self.rotationSpeed = 5
    self.invulnerableFrames = 0
end

function Ship:update()
    if gameState ~= "playing" then return end
    
    if self.invulnerableFrames > 0 then
        self.invulnerableFrames = self.invulnerableFrames - 1
    end
    
    self:handleInput()
    self:applyPhysics()
    self:updatePosition()
    self:wrapScreen()
end

function Ship:handleInput()
    if playdate.buttonIsPressed(playdate.kButtonLeft) then
        self.angle = self.angle - self.rotationSpeed
    end
    
    if playdate.buttonIsPressed(playdate.kButtonRight) then
        self.angle = self.angle + self.rotationSpeed
    end

    -- Crank rotation
    local crankChange = playdate.getCrankChange()
    if crankChange ~= 0 then
        self.angle = self.angle + crankChange
    end

    if waitForARelease then
        if not playdate.buttonIsPressed(playdate.kButtonA) then
            waitForARelease = false
        end
        self.thrust = false
    elseif playdate.buttonIsPressed(playdate.kButtonA) then
        self:applyThrust()
    else
        self.thrust = false
    end
    
    if playdate.buttonJustPressed(playdate.kButtonB) then
        self:shoot()
    end
end

function Ship:applyThrust()
    self.thrust = true
    self.thrustFrames = (self.thrustFrames or 0) + 1
    if self.thrustFrames % 5 == 1 then sfx.thrust:playNote(110, 1, 0.08) end
    local radians = math.rad(self.angle)
    self.velocity.x = self.velocity.x + math.sin(radians) * self.thrustPower
    self.velocity.y = self.velocity.y - math.cos(radians) * self.thrustPower
end

function Ship:applyPhysics()
    self.velocity.x = self.velocity.x * self.friction
    self.velocity.y = self.velocity.y * self.friction
end

function Ship:updatePosition()
    self.x = self.x + self.velocity.x
    self.y = self.y + self.velocity.y
end

function Ship:wrapScreen()
    if self.x < 0 then
        self.x = SCREEN_WIDTH
    elseif self.x > SCREEN_WIDTH then
        self.x = 0
    end
    
    if self.y < 0 then
        self.y = SCREEN_HEIGHT
    elseif self.y > SCREEN_HEIGHT then
        self.y = 0
    end
end

function Ship:shoot()
    local radians = math.rad(self.angle)
    local bullet = Bullet(
        self.x + math.sin(radians) * 10,
        self.y - math.cos(radians) * 10,
        math.sin(radians) * 8,
        -math.cos(radians) * 8
    )
    table.insert(bullets, bullet)
    sfx.shot:playNote(880, 1, 0.07)
end

function Ship:draw()
    if gameState ~= "playing" then return end
    
    -- Blink while invulnerable
    if self.invulnerableFrames > 0
        and (self.invulnerableFrames // INVULNERABLE_BLINK_FRAMES) % 2 == 1 then
        return
    end
    
    self:drawShipBody()
    
    if self.thrust then
        self:drawThrustFlame()
    end
end

function Ship:drawShipBody()
    local points = {
        {0, -8}, {-6, 8}, {0, 4}, {6, 8}, {0, -8}
    }
    
    -- a solid ship: the hairline outline was lost among the rocks
    local radians = math.rad(self.angle)
    local cosA = math.cos(radians)
    local sinA = math.sin(radians)
    local flat = {}
    for i = 1, #points - 1 do
        flat[#flat + 1] = points[i][1] * cosA - points[i][2] * sinA + self.x
        flat[#flat + 1] = points[i][1] * sinA + points[i][2] * cosA + self.y
    end
    gfx.fillPolygon(table.unpack(flat))
    self:drawRotatedLines(points)
end

function Ship:drawThrustFlame()
    local thrustPoints = {
        {-3, 8}, {0, 14}, {3, 8}
    }
    
    self:drawRotatedLines(thrustPoints)
end

function Ship:drawRotatedLines(points)
    local radians = math.rad(self.angle)
    local cosA = math.cos(radians)
    local sinA = math.sin(radians)
    
    for i = 1, #points - 1 do
        local x1 = points[i][1] * cosA - points[i][2] * sinA + self.x
        local y1 = points[i][1] * sinA + points[i][2] * cosA + self.y
        local x2 = points[i+1][1] * cosA - points[i+1][2] * sinA + self.x
        local y2 = points[i+1][1] * sinA + points[i+1][2] * cosA + self.y
        
        gfx.drawLine(x1, y1, x2, y2)
    end
end

class('Asteroid').extends()

local ASTEROID_SPEED_RANGE = 2
local ANGLE_VELOCITY_RANGE = 4
local RADIUS_MULTIPLIER = 8
-- Each split makes the fragments this much faster (size 3 = 1x, 2 = 1.25x, 1 = 1.5x)
local FRAGMENT_SPEEDUP = 0.25
local SHAPE_VARIATION = 0.4
-- The rock count stops at ten in wave 7; from wave 8 the rocks get 5% faster a
-- wave instead, up to half as fast again (wave 17).
local WAVE_SPEEDUP_FROM = 7
local WAVE_SPEEDUP = 0.05
local WAVE_SPEEDUP_MAX = 0.5

function rockSpeedScale(w)
    return 1 + math.min(WAVE_SPEEDUP_MAX, math.max(0, w - WAVE_SPEEDUP_FROM) * WAVE_SPEEDUP)
end

function Asteroid:init(x, y, size)
    Asteroid.super.init(self)
    self.x = x
    self.y = y
    self.size = size or 3
    local speedRange = ASTEROID_SPEED_RANGE * (1 + (3 - self.size) * FRAGMENT_SPEEDUP) * rockSpeedScale(wave)
    self.velocity = {
        x = (math.random() - 0.5) * speedRange,
        y = (math.random() - 0.5) * speedRange
    }
    self.angle = math.random() * 360
    self.angleVelocity = (math.random() - 0.5) * ANGLE_VELOCITY_RANGE
    self.radius = self.size * RADIUS_MULTIPLIER
    self.points = self:generatePoints()
end

function Asteroid:generatePoints()
    local points = {}
    local numPoints = 8
    
    for i = 1, numPoints do
        local angle = (i / numPoints) * 2 * math.pi
        local radiusVariation = (math.random() - 0.5) * self.radius * SHAPE_VARIATION
        local pointRadius = self.radius + radiusVariation
        local x = math.cos(angle) * pointRadius
        local y = math.sin(angle) * pointRadius
        table.insert(points, {x, y})
    end
    
    return points
end

function Asteroid:update()
    self.x = self.x + self.velocity.x
    self.y = self.y + self.velocity.y
    self.angle = self.angle + self.angleVelocity
    
    self:wrapScreen()
end

function Asteroid:wrapScreen()
    if self.x < -self.radius then
        self.x = SCREEN_WIDTH + self.radius
    elseif self.x > SCREEN_WIDTH + self.radius then
        self.x = -self.radius
    end
    
    if self.y < -self.radius then
        self.y = SCREEN_HEIGHT + self.radius
    elseif self.y > SCREEN_HEIGHT + self.radius then
        self.y = -self.radius
    end
end

function Asteroid:draw()
    local radians = math.rad(self.angle)
    local cosA = math.cos(radians)
    local sinA = math.sin(radians)
    
    for i = 1, #self.points do
        local nextI = (i % #self.points) + 1
        
        local x1 = self.points[i][1] * cosA - self.points[i][2] * sinA + self.x
        local y1 = self.points[i][1] * sinA + self.points[i][2] * cosA + self.y
        local x2 = self.points[nextI][1] * cosA - self.points[nextI][2] * sinA + self.x
        local y2 = self.points[nextI][1] * sinA + self.points[nextI][2] * cosA + self.y
        
        gfx.drawLine(x1, y1, x2, y2)
    end
end

function Asteroid:split()
    if self.size > 1 then
        local newAsteroids = {}
        for i = 1, 2 do
            local newAsteroid = Asteroid(
                self.x + (math.random() - 0.5) * 20,
                self.y + (math.random() - 0.5) * 20,
                self.size - 1
            )
            table.insert(newAsteroids, newAsteroid)
        end
        return newAsteroids
    end
    return {}
end

class('Bullet').extends()

local BULLET_LIFETIME = 60
local BULLET_RADIUS = 2

function Bullet:init(x, y, vx, vy)
    Bullet.super.init(self)
    self.x = x
    self.y = y
    self.velocity = {x = vx, y = vy}
    self.life = BULLET_LIFETIME
    self.radius = BULLET_RADIUS
end

function Bullet:update()
    self.x = self.x + self.velocity.x
    self.y = self.y + self.velocity.y
    self.life = self.life - 1
    
    self:wrapScreen()
    
    return self.life > 0
end

function Bullet:wrapScreen()
    if self.x < 0 then
        self.x = SCREEN_WIDTH
    elseif self.x > SCREEN_WIDTH then
        self.x = 0
    end
    
    if self.y < 0 then
        self.y = SCREEN_HEIGHT
    elseif self.y > SCREEN_HEIGHT then
        self.y = 0
    end
end

function Bullet:draw()
    gfx.fillCircleAtPoint(self.x, self.y, self.radius)
end

function checkCollision(obj1, obj2)
    local distance = getDistance(obj1.x, obj1.y, obj2.x, obj2.y)
    return distance < (obj1.radius + obj2.radius)
end

local MIN_SPAWN_DISTANCE = 100
local DEFAULT_ASTEROID_SIZE = 3

function spawnAsteroids(count)
    for i = 1, count do
        local x, y = generateSafeSpawnPosition()
        table.insert(asteroids, Asteroid(x, y, DEFAULT_ASTEROID_SIZE))
    end
end

function generateSafeSpawnPosition()
    local x, y
    repeat
        x = math.random() * SCREEN_WIDTH
        y = math.random() * SCREEN_HEIGHT
    until getDistance(x, y, ship.x, ship.y) > MIN_SPAWN_DISTANCE
    return x, y
end

function getDistance(x1, y1, x2, y2)
    local dx = x1 - x2
    local dy = y1 - y2
    return math.sqrt(dx * dx + dy * dy)
end

function initializeFonts()
    titleFont = gfx.getSystemFont()
    gameFont = gfx.getSystemFont()
end

function loadHighScore()
    local datastore = playdate.datastore
    local data = datastore.read()
    if data and data.highScore then
        highScore = data.highScore
    end
end

function saveHighScore()
    local datastore = playdate.datastore
    datastore.write({highScore = highScore})
end

function saveHighScoreIfNeeded()
    -- Strictly higher only: tying the old best is not a new high score.
    newHighScore = score > highScore
    if newHighScore then
        highScore = score
        saveHighScore()
    end
end

local STARTING_LIVES = 3
local INITIAL_ASTEROID_COUNT = 4

function resetGame()
    ship = Ship()
    asteroids = {}
    bullets = {}
    score = 0
    lives = STARTING_LIVES
    newHighScore = false
    wave = 1
    waveCardFrames = WAVE_CARD_FRAMES
    spawnAsteroids(INITIAL_ASTEROID_COUNT)
end

function startGame()
    resetGame()
    waitForARelease = true
    gameState = "playing"
end

function initializeTitleAssets()
    -- Generate starfield
    titleStars = {}
    for i = 1, 40 do
        table.insert(titleStars, {
            x = math.random(0, SCREEN_WIDTH),
            y = math.random(0, SCREEN_HEIGHT)
        })
    end

    -- Generate decorative asteroids
    titleAsteroids = {}
    local positions = {
        {x = 60,  y = 60,  radius = 24},
        {x = 340, y = 45,  radius = 14},
        {x = 45,  y = 190, radius = 12},
        {x = 355, y = 180, radius = 16},
    }
    for _, pos in ipairs(positions) do
        local pts = {}
        local numPoints = 8
        for i = 1, numPoints do
            local baseAngle = (i / numPoints) * 2 * math.pi
            local angleJitter = (math.random() - 0.5) * 0.4  -- ±~12 degrees
            local angle = baseAngle + angleJitter
            local variation = (math.random() - 0.5) * pos.radius * 0.7
            local r = pos.radius + variation
            table.insert(pts, {math.cos(angle) * r, math.sin(angle) * r})
        end
        table.insert(titleAsteroids, {
            x = pos.x,
            y = pos.y,
            angle = math.random() * 360,
            angleVel = (math.random() - 0.5) * 1.5,
            points = pts,
            radius = pos.radius,
        })
    end
end

function updateTitleAsteroids()
    for _, ast in ipairs(titleAsteroids) do
        ast.angle = ast.angle + ast.angleVel
    end
end

function drawBackground()
    -- Draw starfield
    gfx.setColor(gfx.kColorWhite)
    for _, star in ipairs(titleStars) do
        gfx.fillRect(star.x, star.y, 1, 1)
    end

    -- Update and draw decorative asteroids
    updateTitleAsteroids()
    for _, ast in ipairs(titleAsteroids) do
        local radians = math.rad(ast.angle)
        local cosA = math.cos(radians)
        local sinA = math.sin(radians)
        for i = 1, #ast.points do
            local nextI = (i % #ast.points) + 1
            local x1 = ast.points[i][1] * cosA - ast.points[i][2] * sinA + ast.x
            local y1 = ast.points[i][1] * sinA + ast.points[i][2] * cosA + ast.y
            local x2 = ast.points[nextI][1] * cosA - ast.points[nextI][2] * sinA + ast.x
            local y2 = ast.points[nextI][1] * sinA + ast.points[nextI][2] * cosA + ast.y
            gfx.drawLine(x1, y1, x2, y2)
        end
    end
end

function drawShipGraphic(cx, cy, scale)
    -- Draw a small ship pointing up at (cx, cy)
    local pts = {
        {0, -8}, {-6, 8}, {0, 4}, {6, 8}, {0, -8}
    }
    for i = 1, #pts - 1 do
        gfx.drawLine(
            cx + pts[i][1] * scale, cy + pts[i][2] * scale,
            cx + pts[i+1][1] * scale, cy + pts[i+1][2] * scale
        )
    end
end

-- Destroyed ship fragment animation state
local shipFragments = {}

function initializeShipFragments()
    local fragments = {
        {{0, -8}, {-6, 8}},   -- left edge
        {{0, -8}, {6, 8}},    -- right edge
        {{-6, 8}, {0, 4}},    -- bottom-left notch
        {{6, 8}, {0, 4}},     -- bottom-right notch
    }
    local drifts = {
        {dx = -0.3, dy = -0.15, dRot = 0.8},
        {dx = 0.3,  dy = -0.15, dRot = -0.8},
        {dx = -0.2, dy = 0.25,  dRot = 1.2},
        {dx = 0.2,  dy = 0.25,  dRot = -1.2},
    }
    shipFragments = {}
    for i, frag in ipairs(fragments) do
        table.insert(shipFragments, {
            p1 = {frag[1][1], frag[1][2]},
            p2 = {frag[2][1], frag[2][2]},
            ox = 0, oy = 0, rot = 0,
            dx = drifts[i].dx,
            dy = drifts[i].dy,
            dRot = drifts[i].dRot,
        })
    end
end

function updateShipFragments()
    for _, f in ipairs(shipFragments) do
        f.ox = f.ox + f.dx
        f.oy = f.oy + f.dy
        f.rot = f.rot + f.dRot
    end
end

function drawDestroyedShipGraphic(cx, cy, scale)
    for _, f in ipairs(shipFragments) do
        local rot = math.rad(f.rot)
        local cosR = math.cos(rot)
        local sinR = math.sin(rot)
        local mx = (f.p1[1] + f.p2[1]) / 2
        local my = (f.p1[2] + f.p2[2]) / 2
        local pts = {}
        for _, p in ipairs({f.p1, f.p2}) do
            local dx = p[1] - mx
            local dy = p[2] - my
            local rx = dx * cosR - dy * sinR + mx + f.ox
            local ry = dx * sinR + dy * cosR + my + f.oy
            table.insert(pts, {rx, ry})
        end
        gfx.drawLine(
            cx + pts[1][1] * scale, cy + pts[1][2] * scale,
            cx + pts[2][1] * scale, cy + pts[2][2] * scale
        )
    end
end

function drawCenteredText(text, y)
    local w = gfx.getTextSize(text)
    gfx.drawText(text, (SCREEN_WIDTH - w) / 2, y)
end

function drawTitleScreen()
    gfx.setColor(gfx.kColorWhite)
    drawBackground()

    gfx.setImageDrawMode(gfx.kDrawModeFillWhite)
    gfx.setFont(titleFont)

    -- Title with decorative underline
    local titleText = "CRANKOIDS"
    local titleWidth = gfx.getTextSize(titleText)
    local titleX = (SCREEN_WIDTH - titleWidth) / 2
    local titleY = 50
    gfx.drawText(titleText, titleX, titleY)

    -- Underline with diamond endpoints
    local lineY = titleY + 20
    local lineLeft = titleX + 10
    local lineRight = titleX + titleWidth - 10
    gfx.drawLine(lineLeft, lineY, lineRight, lineY)
    -- Left diamond
    gfx.fillCircleAtPoint(lineLeft, lineY, 2)
    -- Right diamond
    gfx.fillCircleAtPoint(lineRight, lineY, 2)

    gfx.setFont(gameFont)

    -- Ship graphic
    gfx.setColor(gfx.kColorWhite)
    drawShipGraphic(SCREEN_WIDTH / 2, 100, 1.2)

    -- Controls
    gfx.setImageDrawMode(gfx.kDrawModeFillWhite)
    gfx.setFont(gameFont)
    drawCenteredText("Crank/D-Pad: Rotate  Ⓐ Thrust  Ⓑ Shoot", 135)

    -- High score
    if highScore > 0 then
        drawCenteredText("High Score: " .. highScore, 165)
    end

    -- Blinking start prompt
    titleBlinkTimer = titleBlinkTimer + 1
    if titleBlinkTimer >= 30 then
        titleBlinkTimer = 0
        titleBlinkVisible = not titleBlinkVisible
    end
    if titleBlinkVisible then
        drawCenteredText("Press Ⓐ to Start", 215)
    end
end

function drawGameOverScreen()
    gfx.setColor(gfx.kColorWhite)
    drawBackground()

    gfx.setImageDrawMode(gfx.kDrawModeFillWhite)
    gfx.setFont(titleFont)

    -- Title with underline
    local gameOverText = "GAME OVER"
    local gameOverWidth = gfx.getTextSize(gameOverText)
    local goX = (SCREEN_WIDTH - gameOverWidth) / 2
    local goY = 55
    gfx.drawText(gameOverText, goX, goY)

    local lineY = goY + 20
    local lineLeft = goX + 10
    local lineRight = goX + gameOverWidth - 10
    gfx.drawLine(lineLeft, lineY, lineRight, lineY)
    gfx.fillCircleAtPoint(lineLeft, lineY, 2)
    gfx.fillCircleAtPoint(lineRight, lineY, 2)

    -- Animated destroyed ship graphic
    gfx.setColor(gfx.kColorWhite)
    updateShipFragments()
    drawDestroyedShipGraphic(SCREEN_WIDTH / 2, 105, 1.5)

    gfx.setImageDrawMode(gfx.kDrawModeFillWhite)
    gfx.setFont(gameFont)

    -- Score
    drawCenteredText("Score: " .. score, 135)

    -- High score info
    if newHighScore then
        drawCenteredText("NEW HIGH SCORE!", 155)
    elseif highScore > 0 then
        drawCenteredText("Best: " .. highScore, 155)
    end

    -- Blinking prompt
    titleBlinkTimer = titleBlinkTimer + 1
    if titleBlinkTimer >= 30 then
        titleBlinkTimer = 0
        titleBlinkVisible = not titleBlinkVisible
    end
    if titleBlinkVisible then
        drawCenteredText("Ⓐ Go back to Start Screen", 210)
    end
end

function drawGameUI()
    gfx.setImageDrawMode(gfx.kDrawModeFillWhite)
    gfx.setFont(gameFont)
    -- a black plate keeps the numbers readable when a rock drifts under them
    local scoreText, livesText = "Score: " .. score, "Lives: " .. lives
    gfx.setColor(gfx.kColorBlack)
    gfx.fillRect(6, 8, gfx.getTextSize(scoreText) + 8, 20)
    gfx.fillRect(6, 28, gfx.getTextSize(livesText) + 8, 20)
    gfx.drawText(scoreText, 10, 10)
    gfx.drawText(livesText, 10, 30)
    if waveCardFrames > 0 then
        waveCardFrames = waveCardFrames - 1
        drawCenteredText("Wave " .. wave, 60)
    end
end

function updateGame()
    ship:update()
    
    for i = #bullets, 1, -1 do
        if not bullets[i]:update() then
            table.remove(bullets, i)
        end
    end
    
    for _, asteroid in ipairs(asteroids) do
        asteroid:update()
    end
    
    checkBulletAsteroidCollisions()
    checkShipAsteroidCollisions()
    
    if #asteroids == 0 then
        -- One large rock is worth 1700 points in all. Counting rocks by score
        -- fed on itself (4, 10, 27, 73...), so the wave sets the number.
        wave = wave + 1
        waveCardFrames = WAVE_CARD_FRAMES
        sfx.wave:playNote(523, 1, 0.25)
        spawnAsteroids(math.min(INITIAL_ASTEROID_COUNT + wave - 1, 10))
    end
end

function checkBulletAsteroidCollisions()
    for i = #bullets, 1, -1 do
        for j = #asteroids, 1, -1 do
            if bullets[i] and asteroids[j] and checkCollision(bullets[i], asteroids[j]) then
                local newAsteroids = asteroids[j]:split()
                for _, newAst in ipairs(newAsteroids) do
                    table.insert(asteroids, newAst)
                end
                
                score = score + (4 - asteroids[j].size) * 100
                sfx.blast:playNote(520 - asteroids[j].size * 130, 1, 0.25)
                
                table.remove(asteroids, j)
                table.remove(bullets, i)
                break
            end
        end
    end
end

function checkShipAsteroidCollisions()
    if ship.invulnerableFrames > 0 then return end
    for _, asteroid in ipairs(asteroids) do
        if checkCollision(ship, asteroid) then
            lives = lives - 1
            sfx.death:playNote(98, 1, 0.6)
            if lives <= 0 then
                saveHighScoreIfNeeded()
                titleBlinkTimer = 0
                titleBlinkVisible = true
                initializeShipFragments()
                gameOverFrames = 0
                gameState = "gameOver"
            else
                ship = Ship()
                ship.invulnerableFrames = RESPAWN_INVULNERABLE_FRAMES
            end
            break
        end
    end
end

function drawGame()
    gfx.setColor(gfx.kColorWhite)
    ship:draw()
    
    for _, bullet in ipairs(bullets) do
        bullet:draw()
    end
    
    for _, asteroid in ipairs(asteroids) do
        asteroid:draw()
    end
    
    drawGameUI()
end

function playdate.update()
    gfx.clear(gfx.kColorBlack)
    -- a turn made on the title must not spin the ship at the start
    if gameState ~= "playing" then playdate.getCrankChange() end
    
    if gameState == "start" then
        if playdate.buttonJustPressed(playdate.kButtonA) then
            startGame()
        end
        
        drawTitleScreen()
        
    elseif gameState == "playing" then
        updateGame()
        drawGame()
        
    elseif gameState == "gameOver" then
        gameOverFrames = gameOverFrames + 1
        if gameOverFrames > 40 and playdate.buttonJustPressed(playdate.kButtonA) then
            titleBlinkTimer = 0
            titleBlinkVisible = true
            gameState = "start"
        end
        
        drawGameOverScreen()
    end
end

initializeFonts()
-- Cranking in the system menu or while locked piles up in getCrankChange();
-- discard it so the ship does not spin on return.
function playdate.gameWillResume()
    playdate.getCrankChange()
end
playdate.deviceDidUnlock = playdate.gameWillResume

-- Leaving mid-run keeps a record, on disk only: game over can still call it.
local function keepBest()
    if score > highScore then playdate.datastore.write({highScore = score}) end
end
playdate.gameWillTerminate = keepBest
playdate.deviceWillSleep = keepBest

loadHighScore()
initializeTitleAssets()