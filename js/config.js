// skylineglobaltrust — Client configuration
// Replace these values with your Supabase project credentials.
// ONLY the public anon key belongs here. Never expose the service_role key.
const APP_CONFIG = {
  supabaseUrl: 'https://tqiemcuikhkqaikamrud.supabase.co',
  supabaseAnonKey: 'eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZSIsInJlZiI6InRxaWVtY3Vpa2hrcWFpa2FtcnVkIiwicm9sZSI6ImFub24iLCJpYXQiOjE3OTg0NjczOTUsImV4cCI6MjExNDA0MzM5NX0.h2-j6DdVzhzemzUbw4cspuuYM3lO-7xnFCycm4Bs-Oc',
  bankName: 'skylineglobaltrust',
  currencySymbols: {
    USD: '$', EUR: '€', GBP: '£', NGN: '₦', CAD: 'C$'
  },
  pageSize: 10
};
