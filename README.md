# Tangent Line Follower
A repository for archiving a competition line follower.

## Competition Details and Our Achievement
The competition took place on Saturday 19th December 2026 at Kalmadi Shamaro High School, Ganeshnagar, Erandwane, Pune.
We achieved the 3rd place at this competition out of 15 schools.

## Mistakes and Room for Improvement
Some things we messed up during the competition:

### The 1kg Rule Misunderstanding
In the rulebook of the competition (which you can view in the Rulebook folder), weight limit is stated simply as __"1–1.2 kg."__ We assumed that this means 1kg is the minimum limit and 1.2kg is the maximum limit, just like how any other sane person would. We designed the whole robot around the 1kg weight limit, adding ballast and an outer cover for extra weight. However, when we reached at the competition venue, __1kg was actually the maximum weight limit__. We panicked, didn't know what to do, as the weight slowed down the robot as well. Finally, we decided to unscrew the outer cover and ballast tray and remove any unnecessary components which were there simply for show. The robot was now fortunately __~15 seconds faster__. However, the motors we were using were still meant for torque, not pure speed. We changed the speed and the K constant, and hoped that it worked. __It did__. It worked much better than we expected.
But, unfortunately, we couldn't secure 1st place as others designed their robot more around speed rather than weight. 

### The Motor Driver 'Frying' Event
On Monday night, just 5 days before the competition on Saturday, I was running a multimeter between two certain pins on the motor driver. Suddenly, the switch started smoking, and it desoldered the wires connected to it. I couldn't understand what went wrong. When I soldered it back and turned it on, it turned on just fine. Note that during this time there was no code uploaded to the microcontroller so it would only boot up rather than do anything. I didn't pay much attention to it and went to sleep tomorrow. The next day, I finally wired up the motor driver to the motor and uploaded the code. For some reason, motor B wasn't working. We kept troubleshooting the code but there was nothing wrong in the code. We swapped the A channel and B channel on the motor driver. Now, motor A wasn't running. That was the final nail in the coffin. It confirmed that the motor driver's B channel was dead. We tried seeking alternatives like a MOSFET, but that would not work. with only 4 days left, we couldn't order from where we originally ordered the driver from as it took 5 days to be delivered. Fortunately, we found a delivery in 2 days on Amazon. I was extremely anxious whether this motor driver will even arrive in 2 days or not, and whether it'll even arrive in a working condition. Thankfully, it was working and arrived on schedule.

### Key Takeaways
- Always confirm what's broken after seeing an incident
- Don't spend too much from your side if it's only on cosmetics (we bought 600 rupees worth of spray paint and it was of no use as the outer cover had to be removed during the run.)
- Always clear any queries about the rules 
- Focus more on technique and strategy rather than visuals

## Components
Every single component used, its link, quantity and price(INR) is listed in the BOM. The primary components used are listed here:
- __Microcontroller:__ ESP32-WROOM-32
- __Motor Driver:__ TB6612FNG
- __Motor:__ 6V 500RPM 25GA370 DC Metal Geared Motors
- __IR Sensor:__ QRE1113GR 
- __IR Analog Multiplexer (16-channel):__ 74HCT4067
- __IR Array PCBA:__ _Dyoraa Robotics_ 16 Channel IR Sensor Array
- __Battery:__ 2S 7.4V 35C 600mAh Bonka U2 Lithium Polymer (LiPo) Battery
- __Voltage Regulator:__ Mini MP1584

## Some Things I'd Like to Change/Add Next Time About the Robot
- Add a suction impeller (which uses a coreless motor)
- Use micrometal gears like N20 (if there's no minimum weight limit)
- Use a more curved IR array
- Use a custom PCB for simpler wiring if time and money allows
