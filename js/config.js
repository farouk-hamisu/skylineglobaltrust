// MeridianTrustRegion — Client configuration
// Replace these values with your Supabase project credentials.
// ONLY the public anon key belongs here. Never expose the service_role key.
const APP_CONFIG = {
  supabaseUrl: 'https://vbmpagqjymlrrrumcsjs.supabase.co',
  supabaseAnonKey: 'eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZSIsInJlZiI6InZibXBhZ3FqeW1scnJydW1jc2pzIiwicm9sZSI6ImFub24iLCJpYXQiOjE3OTU4NTIyNjksImV4cCI6MjExMTQyODI2OX0.1PC5fLrrN_Vt2z3B4sc4GM3bNnZfayTvFFVvRvfu_nA',
  bankName: 'MeridianTrustRegion',
  currencySymbols: {
    USD: '$', EUR: '€', GBP: '£', NGN: '₦', CAD: 'C$'
  },
  pageSize: 10
};
