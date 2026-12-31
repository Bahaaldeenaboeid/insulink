-- Which meal a check before or after eating belongs to. null = not said, another meal, or a check that is not about a meal.
-- Run after 0002_advice.sql.
alter table glucose_readings
  add column meal_name text check (meal_name in ('breakfast', 'lunch', 'dinner')),
  add constraint meal_name_context check (meal_name is null or context in ('pre_meal', 'post_meal'));
