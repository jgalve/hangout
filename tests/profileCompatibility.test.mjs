import assert from 'node:assert/strict'
import test from 'node:test'
import {calculateCompatibilityScore,getZodiacSign} from '../src/lib/profileCompatibility.js'

const viewer={
  birth_date:'1990-01-21',
  hangout_personality:['Coffee','Explore','Music'],
  custom_hangout_personality:'Reading',
  dating_intention:'New friends',
}
const candidate={
  zodiac_sign:'Libra',
  hangout_personality:['Coffee','Explore','Music'],
  custom_hangout_personality:'Reading',
  dating_intention:'New friends',
  shared_places:[{id:'one'},{id:'two'}],
}

test('assigns zodiac signs on both sides of cusp dates',()=>{
  assert.equal(getZodiacSign('2000-02-18'),'Aquarius')
  assert.equal(getZodiacSign('2000-02-19'),'Pisces')
  assert.equal(getZodiacSign('2000-12-22'),'Capricorn')
})

test('rejects invalid calendar dates',()=>{
  assert.equal(getZodiacSign('2001-02-29'),null)
  assert.equal(getZodiacSign('2000-13-01'),null)
})

test('applies complementary, same-element, neutral, and friction zodiac points scaled to 30%',()=>{
  assert.equal(calculateCompatibilityScore(viewer,{...candidate,zodiac_sign:'Aries'}),100)
  assert.equal(calculateCompatibilityScore(viewer,{...candidate,zodiac_sign:'Libra'}),97)
  assert.equal(calculateCompatibilityScore(viewer,{...candidate,zodiac_sign:'Cancer'}),85)
  assert.equal(calculateCompatibilityScore(viewer,{...candidate,zodiac_sign:'Taurus'}),79)
})

test('includes custom personality labels in profile similarity',()=>{
  assert.equal(calculateCompatibilityScore(
    viewer,
    {...candidate,hangout_personality:['Coffee','Explore','Music'],custom_hangout_personality:'Reading'},
  ),97)
  assert.equal(calculateCompatibilityScore(
    viewer,
    {...candidate,hangout_personality:['Coffee','Explore','Music'],custom_hangout_personality:'Hiking',zodiac_sign:'Pisces'},
  ),67)
})

test('returns no score when either zodiac sign is unavailable',()=>{
  assert.equal(calculateCompatibilityScore(viewer,{...candidate,zodiac_sign:null}),null)
  assert.equal(calculateCompatibilityScore({...viewer,birth_date:null},candidate),null)
})
