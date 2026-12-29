--!strict
-- Written by art/make_model_data.py. Sizes and positions of the Blender models, in studs.

export type Entry = { size: Vector3, centre: Vector3, pivot: Vector3, muzzle: Vector3 }

local ModelData: { [string]: Entry } = {
	soldier_body = { size = Vector3.new(1.529, 2.13, 1.592), centre = Vector3.new(0.026, 2.225, -0.079), pivot = Vector3.new(0, 0, 0), muzzle = Vector3.new(0, 0, 0) },
	soldier_legL = { size = Vector3.new(0.48, 1.2, 0.66), centre = Vector3.new(-0.25, 0.6, -0.08), pivot = Vector3.new(-0.25, 1.1, 0), muzzle = Vector3.new(0, 0, 0) },
	soldier_legR = { size = Vector3.new(0.48, 1.2, 0.66), centre = Vector3.new(0.25, 0.6, -0.08), pivot = Vector3.new(0.25, 1.1, 0), muzzle = Vector3.new(0, 0, 0) },
	leader_body = { size = Vector3.new(1.53, 2.97, 1.615), centre = Vector3.new(0.025, 2.335, -0.067), pivot = Vector3.new(0, 0, 0), muzzle = Vector3.new(0, 0, 0) },
	leader_legL = { size = Vector3.new(0.48, 1.2, 0.66), centre = Vector3.new(-0.25, 0.6, -0.08), pivot = Vector3.new(-0.25, 1.1, 0), muzzle = Vector3.new(0, 0, 0) },
	leader_legR = { size = Vector3.new(0.48, 1.2, 0.66), centre = Vector3.new(0.25, 0.6, -0.08), pivot = Vector3.new(0.25, 1.1, 0), muzzle = Vector3.new(0, 0, 0) },
	grunt_body = { size = Vector3.new(3.245, 2.895, 1.801), centre = Vector3.new(-0.358, 2.342, 0.48), pivot = Vector3.new(0, 0, 0), muzzle = Vector3.new(0, 0, 0) },
	grunt_legL = { size = Vector3.new(0.46, 1.232, 0.84), centre = Vector3.new(0.27, 0.616, 0.2), pivot = Vector3.new(0.25, 1.1, 0), muzzle = Vector3.new(0, 0, 0) },
	grunt_legR = { size = Vector3.new(0.46, 1.232, 0.84), centre = Vector3.new(-0.27, 0.616, 0.2), pivot = Vector3.new(-0.25, 1.1, 0), muzzle = Vector3.new(0, 0, 0) },
	runner_body = { size = Vector3.new(3.209, 2.72, 2.259), centre = Vector3.new(0.296, 2.36, 0.18), pivot = Vector3.new(0, 0, 0), muzzle = Vector3.new(0, 0, 0) },
	runner_legL = { size = Vector3.new(0.34, 1.222, 0.765), centre = Vector3.new(0.2, 0.611, 0.197), pivot = Vector3.new(0.2, 1.1, 0), muzzle = Vector3.new(0, 0, 0) },
	runner_legR = { size = Vector3.new(0.34, 1.222, 0.765), centre = Vector3.new(-0.2, 0.611, 0.197), pivot = Vector3.new(-0.2, 1.1, 0), muzzle = Vector3.new(0, 0, 0) },
	brute_body = { size = Vector3.new(5.04, 2.8, 2.521), centre = Vector3.new(-0.3, 2.18, 0.341), pivot = Vector3.new(0, 0, 0), muzzle = Vector3.new(0, 0, 0) },
	brute_legL = { size = Vector3.new(0.72, 1.247, 1.06), centre = Vector3.new(0.44, 0.623, 0.2), pivot = Vector3.new(0.44, 1.1, 0), muzzle = Vector3.new(0, 0, 0) },
	brute_legR = { size = Vector3.new(0.72, 1.247, 1.06), centre = Vector3.new(-0.44, 0.623, 0.2), pivot = Vector3.new(-0.44, 1.1, 0), muzzle = Vector3.new(0, 0, 0) },
	boss_body = { size = Vector3.new(4.84, 4.13, 3.23), centre = Vector3.new(0, 2.405, 0.145), pivot = Vector3.new(0, 0, 0), muzzle = Vector3.new(0, 0, 0) },
	boss_legL = { size = Vector3.new(0.8, 1.25, 1.14), centre = Vector3.new(0.48, 0.625, 0.2), pivot = Vector3.new(0.48, 1.1, 0), muzzle = Vector3.new(0, 0, 0) },
	boss_legR = { size = Vector3.new(0.8, 1.25, 1.14), centre = Vector3.new(-0.48, 0.625, 0.2), pivot = Vector3.new(-0.48, 1.1, 0), muzzle = Vector3.new(0, 0, 0) },
	gun1 = { size = Vector3.new(0.36, 1.14, 1.412), centre = Vector3.new(0, 0.16, -0.314), pivot = Vector3.new(0, 0, 0), muzzle = Vector3.new(0, 0.46, -1.02) },
	gun2 = { size = Vector3.new(0.414, 1.44, 2.277), centre = Vector3.new(0, -0.027, -0.229), pivot = Vector3.new(0, 0, 0), muzzle = Vector3.new(0, 0.378, -1.368) },
	gun3 = { size = Vector3.new(0.634, 0.936, 2.769), centre = Vector3.new(0, 0.116, -0.482), pivot = Vector3.new(0, 0, 0), muzzle = Vector3.new(0, 0.413, -1.866) },
	gun4 = { size = Vector3.new(0.402, 1.535, 3.075), centre = Vector3.new(0, 0.161, -0.496), pivot = Vector3.new(0, 0, 0), muzzle = Vector3.new(0, 0.344, -2.034) },
	gun5 = { size = Vector3.new(0.936, 1.974, 3.044), centre = Vector3.new(0, 0.324, -1.067), pivot = Vector3.new(0, 0, 0), muzzle = Vector3.new(0, 0.449, -2.589) },
	gun6 = { size = Vector3.new(0.565, 1.467, 3.762), centre = Vector3.new(0, 0.365, -0.864), pivot = Vector3.new(0, 0, 0), muzzle = Vector3.new(0, 0.405, -2.745) },
	crate = { size = Vector3.new(7.01, 4.53, 4.425), centre = Vector3.new(0, 2.265, 0.018), pivot = Vector3.new(0, 0, 0), muzzle = Vector3.new(0, 0, 0) },
	gate_frame = { size = Vector3.new(24.7, 7.4, 1.5), centre = Vector3.new(0, 3.7, 0), pivot = Vector3.new(0, 0, 0), muzzle = Vector3.new(0, 0, 0) },
	tower = { size = Vector3.new(4.25, 10.92, 4.25), centre = Vector3.new(0, 5.46, 0), pivot = Vector3.new(0, 0, 0), muzzle = Vector3.new(0, 0, 0) },
	tower_trim = { size = Vector3.new(4.4, 5.38, 4.4), centre = Vector3.new(0, 7.99, 0), pivot = Vector3.new(0, 0, 0), muzzle = Vector3.new(0, 0, 0) },
	banner = { size = Vector3.new(3.4, 8.45, 1.663), centre = Vector3.new(0, 4.225, 0), pivot = Vector3.new(0, 0, 0), muzzle = Vector3.new(0, 0, 0) },
	banner_trim = { size = Vector3.new(2.5, 4.278, 0.2), centre = Vector3.new(0, 5.081, 0.36), pivot = Vector3.new(0, 0, 0), muzzle = Vector3.new(0, 0, 0) },
	lamp = { size = Vector3.new(1.755, 7.68, 1.755), centre = Vector3.new(0, 3.84, 0), pivot = Vector3.new(0, 0, 0), muzzle = Vector3.new(0, 0, 0) },
	rock_a = { size = Vector3.new(7.256, 4.8, 3.558), centre = Vector3.new(0.772, 12.35, -0.077), pivot = Vector3.new(0, 0, 0), muzzle = Vector3.new(0, 0, 0) },
	rock_a_trim = { size = Vector3.new(12.701, 9.95, 12.889), centre = Vector3.new(-0.21, 4.975, -0.025), pivot = Vector3.new(0, 0, 0), muzzle = Vector3.new(0, 0, 0) },
	rock_b = { size = Vector3.new(7.135, 5.015, 6.8), centre = Vector3.new(-0.403, 11.22, 0.08), pivot = Vector3.new(0, 0, 0), muzzle = Vector3.new(0, 0, 0) },
	rock_b_trim = { size = Vector3.new(12.978, 9.15, 12.444), centre = Vector3.new(-0.026, 4.575, -0.72), pivot = Vector3.new(0, 0, 0), muzzle = Vector3.new(0, 0, 0) },
	coin = { size = Vector3.new(2.2, 2.2, 0.62), centre = Vector3.new(0, 1.1, 0), pivot = Vector3.new(0, 0, 0), muzzle = Vector3.new(0, 0, 0) },
	gem = { size = Vector3.new(2, 2.05, 1.6), centre = Vector3.new(0, 1.025, 0), pivot = Vector3.new(0, 0, 0), muzzle = Vector3.new(0, 0, 0) },
	chest_closed = { size = Vector3.new(4.36, 3.084, 3.32), centre = Vector3.new(0, 1.542, 0.06), pivot = Vector3.new(0, 0, 0), muzzle = Vector3.new(0, 0, 0) },
	chest_open = { size = Vector3.new(4.36, 4.777, 4.7), centre = Vector3.new(0, 2.388, -0.75), pivot = Vector3.new(0, 0, 0), muzzle = Vector3.new(0, 0, 0) },
	cannon_turret = { size = Vector3.new(5, 4.2, 7.25), centre = Vector3.new(0, 2.1, 1.025), pivot = Vector3.new(0, 0, 0), muzzle = Vector3.new(0, 0, 0) },
}

return ModelData
