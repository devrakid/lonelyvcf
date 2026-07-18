-- ============================================================================
-- SUPABASE SCHEMA & ROW LEVEL SECURITY (RLS) POLICIES
-- Contact Gain Website - Complete Setup
-- ============================================================================

-- Enable UUID extension (if not already enabled)
CREATE EXTENSION IF NOT EXISTS "uuid-ossp";

-- ============================================================================
-- 1. REGISTRATIONS TABLE
-- ============================================================================
CREATE TABLE public.registrations (
  id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
  name VARCHAR(255) NOT NULL,
  phone VARCHAR(20) UNIQUE NOT NULL,
  created_at TIMESTAMP WITH TIME ZONE DEFAULT now()
);

-- Enable Row Level Security for 'registrations'
ALTER TABLE public.registrations ENABLE ROW LEVEL SECURITY;

-- RLS Policy: Allow anonymous users to INSERT into 'registrations'
CREATE POLICY "Allow anonymous insert on registrations" ON public.registrations
  FOR INSERT WITH CHECK (true);

-- RLS Policy: Allow admin users to SELECT from 'registrations'
CREATE POLICY "Allow admin select on registrations" ON public.registrations
  FOR SELECT USING (
    EXISTS (
      SELECT 1 FROM public.profiles 
      WHERE id = auth.uid() AND role = 'admin'
    )
  );

-- RLS Policy: Allow admin users to DELETE from 'registrations'
CREATE POLICY "Allow admin delete on registrations" ON public.registrations
  FOR DELETE USING (
    EXISTS (
      SELECT 1 FROM public.profiles 
      WHERE id = auth.uid() AND role = 'admin'
    )
  );

-- RLS Policy: Deny all other operations for non-admin users on 'registrations'
CREATE POLICY "Deny non-admin operations on registrations" ON public.registrations
  FOR ALL USING (false) WITH CHECK (false);


-- ============================================================================
-- 2. APP_SETTINGS TABLE
-- ============================================================================
CREATE TABLE public.app_settings (
  id INT PRIMARY KEY DEFAULT 1,
  whatsapp_link VARCHAR(255) NOT NULL DEFAULT 'https://chat.whatsapp.com/YOUR_INVITE_LINK',
  target INT NOT NULL DEFAULT 300,
  site_title VARCHAR(255) NOT NULL DEFAULT 'Contact Gain Website',
  vcf_release_date TIMESTAMP WITH TIME ZONE DEFAULT (now() + INTERVAL '7 days'),
  created_at TIMESTAMP WITH TIME ZONE DEFAULT now(),
  updated_at TIMESTAMP WITH TIME ZONE DEFAULT now()
);

-- Insert initial settings if the table is empty
INSERT INTO public.app_settings (id, whatsapp_link, target, site_title, vcf_release_date)
VALUES (1, 'https://chat.whatsapp.com/YOUR_INVITE_LINK', 300, 'Contact Gain Website', now() + INTERVAL '7 days')
ON CONFLICT (id) DO NOTHING;

-- Enable Row Level Security for 'app_settings'
ALTER TABLE public.app_settings ENABLE ROW LEVEL SECURITY;

-- RLS Policy: Allow anonymous users to SELECT from 'app_settings'
CREATE POLICY "Allow anonymous select on app_settings" ON public.app_settings
  FOR SELECT USING (true);

-- RLS Policy: Allow admin users to UPDATE 'app_settings'
CREATE POLICY "Allow admin update on app_settings" ON public.app_settings
  FOR UPDATE USING (
    EXISTS (
      SELECT 1 FROM public.profiles 
      WHERE id = auth.uid() AND role = 'admin'
    )
  ) WITH CHECK (
    EXISTS (
      SELECT 1 FROM public.profiles 
      WHERE id = auth.uid() AND role = 'admin'
    )
  );

-- RLS Policy: Deny INSERT/DELETE on 'app_settings' for all users
CREATE POLICY "Deny insert delete on app_settings" ON public.app_settings
  FOR ALL USING (false) WITH CHECK (false);


-- ============================================================================
-- 3. VISITS TABLE (Visitor Counter)
-- ============================================================================
CREATE TABLE public.visits (
  id INT PRIMARY KEY DEFAULT 1,
  count BIGINT NOT NULL DEFAULT 0,
  last_updated TIMESTAMP WITH TIME ZONE DEFAULT now()
);

-- Insert initial visit count if the table is empty
INSERT INTO public.visits (id, count)
VALUES (1, 0)
ON CONFLICT (id) DO NOTHING;

-- Enable Row Level Security for 'visits'
ALTER TABLE public.visits ENABLE ROW LEVEL SECURITY;

-- RLS Policy: Allow anonymous users to SELECT from 'visits'
CREATE POLICY "Allow anonymous select on visits" ON public.visits
  FOR SELECT USING (true);

-- RLS Policy: Allow anonymous users to UPDATE 'visits' (for incrementing the counter)
CREATE POLICY "Allow anonymous update on visits" ON public.visits
  FOR UPDATE USING (true) WITH CHECK (true);

-- RLS Policy: Deny INSERT/DELETE on 'visits' for all users
CREATE POLICY "Deny insert delete on visits" ON public.visits
  FOR ALL USING (false) WITH CHECK (false);


-- ============================================================================
-- 4. PROFILES TABLE (Admin Role Management)
-- ============================================================================
CREATE TABLE public.profiles (
  id UUID PRIMARY KEY REFERENCES auth.users(id) ON DELETE CASCADE,
  role VARCHAR(50) NOT NULL DEFAULT 'user' CHECK (role IN ('user', 'admin')),
  created_at TIMESTAMP WITH TIME ZONE DEFAULT now(),
  updated_at TIMESTAMP WITH TIME ZONE DEFAULT now()
);

-- Enable Row Level Security for 'profiles'
ALTER TABLE public.profiles ENABLE ROW LEVEL SECURITY;

-- RLS Policy: Allow authenticated users to SELECT their own profile
CREATE POLICY "Allow authenticated select own profile" ON public.profiles
  FOR SELECT USING (auth.uid() = id);

-- RLS Policy: Allow authenticated users to INSERT their own profile (on first login)
CREATE POLICY "Allow authenticated insert own profile" ON public.profiles
  FOR INSERT WITH CHECK (auth.uid() = id);

-- RLS Policy: Allow admin users to SELECT all profiles
CREATE POLICY "Allow admin select all profiles" ON public.profiles
  FOR SELECT USING (
    EXISTS (
      SELECT 1 FROM public.profiles 
      WHERE id = auth.uid() AND role = 'admin'
    )
  );

-- RLS Policy: Allow admin users to UPDATE profiles
CREATE POLICY "Allow admin update profiles" ON public.profiles
  FOR UPDATE USING (
    EXISTS (
      SELECT 1 FROM public.profiles 
      WHERE id = auth.uid() AND role = 'admin'
    )
  ) WITH CHECK (
    EXISTS (
      SELECT 1 FROM public.profiles 
      WHERE id = auth.uid() AND role = 'admin'
    )
  );

-- RLS Policy: Deny DELETE on 'profiles' for all users
CREATE POLICY "Deny delete on profiles" ON public.profiles
  FOR DELETE USING (false);


-- ============================================================================
-- 5. FUNCTIONS & TRIGGERS
-- ============================================================================

-- Function: Create a new profile on user signup
CREATE OR REPLACE FUNCTION public.handle_new_user()
RETURNS TRIGGER AS $$
BEGIN
  INSERT INTO public.profiles (id, role)
  VALUES (NEW.id, 'user');
  RETURN NEW;
END;
$$
LANGUAGE plpgsql SECURITY DEFINER;

-- Trigger: Call handle_new_user() on auth.users INSERT
DROP TRIGGER IF EXISTS on_auth_user_created ON auth.users;
CREATE TRIGGER on_auth_user_created
  AFTER INSERT ON auth.users
  FOR EACH ROW EXECUTE PROCEDURE public.handle_new_user();


-- Function: Get registration count (safe for public access via RLS)
CREATE OR REPLACE FUNCTION public.get_registration_count()
RETURNS BIGINT AS $$
DECLARE
  count BIGINT;
BEGIN
  SELECT COUNT(*) INTO count FROM public.registrations;
  RETURN count;
END;
$$
LANGUAGE plpgsql STABLE SECURITY DEFINER;

-- Grant execute permission to anonymous users
GRANT EXECUTE ON FUNCTION public.get_registration_count() TO anon;


-- Function: Increment visitor count atomically
CREATE OR REPLACE FUNCTION public.increment_visitor_count()
RETURNS BIGINT AS $$
DECLARE
  new_count BIGINT;
BEGIN
  UPDATE public.visits
  SET count = count + 1, last_updated = now()
  WHERE id = 1
  RETURNING count INTO new_count;
  
  RETURN new_count;
END;
$$
LANGUAGE plpgsql SECURITY DEFINER;

-- Grant execute permission to anonymous users
GRANT EXECUTE ON FUNCTION public.increment_visitor_count() TO anon;


-- Function: Check if phone number exists (safe for public access)
CREATE OR REPLACE FUNCTION public.check_phone_exists(phone_number VARCHAR)
RETURNS BOOLEAN AS $$
DECLARE
  exists BOOLEAN;
BEGIN
  SELECT COUNT(*) > 0 INTO exists FROM public.registrations WHERE phone = phone_number;
  RETURN exists;
END;
$$
LANGUAGE plpgsql STABLE SECURITY DEFINER;

-- Grant execute permission to anonymous users
GRANT EXECUTE ON FUNCTION public.check_phone_exists(phone_number VARCHAR) TO anon;


-- ============================================================================
-- 6. INDEXES (Performance Optimization)
-- ============================================================================

-- Index on phone for duplicate detection
CREATE INDEX idx_registrations_phone ON public.registrations(phone);

-- Index on created_at for sorting
CREATE INDEX idx_registrations_created_at ON public.registrations(created_at DESC);

-- Index on profiles role for admin checks
CREATE INDEX idx_profiles_role ON public.profiles(role);


-- ============================================================================
-- 7. NOTES FOR DEPLOYMENT
-- ============================================================================
-- 
-- To make a user an admin:
-- UPDATE public.profiles SET role = 'admin' WHERE id = '<user_id>';
--
-- To set initial admin user (run this after creating your first user account):
-- UPDATE public.profiles SET role = 'admin' WHERE id = (SELECT id FROM auth.users WHERE email = 'your@email.com' LIMIT 1);
--
-- Test the setup:
-- 1. Create a user account via the admin login page
-- 2. Make that user an admin using the SQL above
-- 3. Log in to the admin panel
-- 4. Try creating registrations from the public page
-- 5. Verify admin can see and delete registrations
-- 6. Verify admin can update settings
--
